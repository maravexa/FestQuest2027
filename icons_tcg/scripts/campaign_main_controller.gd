## CampaignMainController — the Campaign menu, reached from the Icons & Minions splash.
## Shows a "BOUNTY BOARD" title over a per-page season subtitle, an identical ProfileBar top
## bar, and the five game modes (Common, Odd, Rare, Exotic, Tournament) presented as bounty
## posters hung side by side inside a dark-grey-bordered board. Each poster fills the board
## vertically and takes an equal 20% of its width, laid out top-to-bottom as: the upper-cased
## mode name (underlined with a bottom-border rule, normalized to one shared font size across
## posters), the deck-preview card-art square (80% of the poster width), and — pinned to the
## foot of the poster — its reward list (doubloon payout + card-drop slot odds). A locked or
## coming-soon tier overlays a translucent black status band across its centre 20% carrying the
## state line and (when locked) the unlock requirement.
##
## The board is paged across seasons with Q/E. The Season 25 tiers are gated by the Campaign win
## track owned by StatsMgr: Common is always playable, while Odd/Rare/Exotic and Tournament stay
## locked (keeping their themed border, but dimmed, with their win prerequisite shown along the
## bottom) until earned — Tournament unlocking after 25 Exotic wins. The Season 26 board is live too,
## but all-or-nothing: every one of its tiers (Common included) stays locked until the season itself
## opens, which is exactly that Tournament unlock — so its posters read "LOCKED / Win 25 Exotic
## matches" until the Season 25 board is cleared. That same unlock opens S26 cards in the shop and the
## S26 guild filters (StatsMgr.is_season_unlocked). Season 27 is unreleased and has NO page at all
## until the Dev Console's `opensesame` reveals it (see _visible_seasons) — a fresh profile sees a
## single-page board and no hint that later seasons exist. Each live season rolls its own bounty
## opponents from its own deck folders (S25 → decks/<tier>/, S26 → decks/s26/<tier>/).
## Hosted as a child of TCGMainController, which shows/hides its menu and listens for back_requested —
## it never frees itself or touches the parent layer directly.
class_name CampaignMainController
extends PanelContainer

## Reaches StatsMgr through the scene tree rather than its global autoload identifier.
## StatsMgr is part of the ProfileMgr autoload cluster whose cyclic dependency makes its
## compile-time global identifier resolve non-deterministically as "Identifier not found"
## (see profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at
## runtime — StatsMgr is always registered by the time the Campaign menu is built.
func _stats() -> Node:
	return get_node("/root/StatsMgr")

signal back_requested
## Emitted when a playable tier is chosen. multiplier scales the doubloon reward for winning
## that tier's match. opponent_deck is the AI deck rolled for that bounty here in the Campaign
## screen — the host (TCGMainController) inherits it rather than choosing its own, so the
## next-deck logic lives entirely on this screen. profile_card_id is the exact card whose art
## the bounty poster is showing — it travels with the deck so the in-match AI identity square
## shows the same face the player clicked on (rather than re-rolling its own). The host launches
## the battle.
## `season` is the Constants.Season the poster belongs to. The host records the match's win or loss
## against THAT season's bounty track — every season runs its own — so it has to travel with the
## selection rather than being assumed.
signal tier_selected(tier_id: String, multiplier: float, opponent_deck: DeckDefinition, profile_card_id: StringName, season: int)

## Campaign tiers, left-to-right, each with its themed poster color and the
## doubloon-reward multiplier applied to a win. Tournament is a five-match gauntlet of Exotic
## matchups (see TCGMainController._advance_tournament): its rewards are all-or-nothing — the
## doubloons (triple Exotic's, 2.5 × 3 = 7.5) and the richer Tournament reward reels are paid
## out only on winning all five; losing any match eliminates the player with nothing. The
## advertised reward range/spins below describe that final clear. Tournament unlocks after 25
## Exotic wins (see StatsMgr.TIER_PREREQS).
const TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32"), "multiplier": 0.5},  # bronze
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD"), "multiplier": 1.0},         # silver
	{"id": "rare", "label": "Rare", "color": Color("#E8B923"), "multiplier": 1.5},       # gold
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD"), "multiplier": 2.5},   # purple
	{"id": "tournament", "label": "Tournament", "color": Color("#C0392B"), "multiplier": 7.5},  # red
]

## Dark grey used for the bounty board's border.
const BOARD_BORDER_COLOR: Color = Color(0.35, 0.35, 0.4)

## White frames the selected bounty poster — the same "this one is picked" idiom the deck-select
## screen uses for its chosen guild, and the one colour no tier owns.
const SELECTION_COLOR: Color = Color.WHITE

## Esc-to-back confirmation, driven from _unhandled_input.

## Muted gold used by the subtitle line's season label.
const SUBTITLE_COLOR: Color = Color(0.82, 0.78, 0.55)

## Height of the header line that carries the BOUNTY BOARD title and the season caption. Fixed, so
## neither half can resize the other and paging cannot move the title.
const HEADER_LINE_HEIGHT: float = 96.0


## The seasons the bounty board can show, paged left/right with Q/E like the CyberGIRL triptych.
## S25 is live. S26 is live only once Constants.S26_RELEASED flips true — until then it behaves
## exactly like the unreleased S27, with no page at all unless a cheat has revealed it. Per entry:
##   `season`     — the Constants.Season this page is, which is what StatsMgr.is_season_unlocked()
##                  is asked about.
##   `available`  — whether the season's posters can be PLAYED at all (false → "Coming Soon"), and
##                  so also whether the page is worth showing while the season is still locked. A
##                  live-but-locked season keeps its page, with every poster reading LOCKED and its
##                  unlock requirement; an unavailable one is hidden outright until unlocked.
##   `deck_root`  — the directory each tier's opponent decks live under (joined with the tier id;
##                  e.g. "res://shared/data/decks/s26/" + "rare" + "/"). Empty for unreleased seasons.
##
## Only S25 follows the per-tier TIER_PREREQS win track. Every later season is all-or-nothing on its
## own season unlock — see _is_tier_unlocked / _unlock_note and StatsMgr.is_season_unlocked.
##
## S26's `available` is deliberately tied to the release flag rather than hardcoded true: leaving it
## true would keep the Season 26 page (and its "clear the S25 board" unlock note) on the bounty board
## of a build where that unlock path does not exist, advertising a season the player cannot reach.
## `available` answers only the RELEASE question — is the season finished enough to advertise. The
## BUILD question (did this binary export the season at all) is applied on top by
## available_seasons(), which is what the board iterates. A const cannot call BuildProfile, and
## keeping the two axes separate is right anyway: the release flag is content-readiness and the
## build tag is packaging.
## The Tutorial page sits FIRST (left of Season 25, one Q press away) but is never the landing
## page — _default_page_index() opens the board on the first non-tutorial page, so returning
## players are not greeted by lessons they finished months ago. Its posters are the five
## TutorialLevels lessons rather than the rarity tiers; see _fill_tutorial_tiers.
const SEASONS: Array[Dictionary] = [
	{"label": "Icons 101 - Tutorial", "season": Constants.Season.S25, "available": true, "tutorial": true, "deck_root": "res://shared/data/decks/tutorial/"},
	{"label": "Season 25 - The Younger Scrolls", "season": Constants.Season.S25, "available": true, "deck_root": "res://shared/data/decks/"},
	{"label": "Season 25 XL - Double Decks", "season": Constants.Season.S25, "available": true, "xl": true, "deck_root": "res://shared/data/decks/xl/"},
	{"label": "Season 26 - Vampirates", "season": Constants.Season.S26, "available": Constants.S26_RELEASED, "deck_root": "res://shared/data/decks/s26/"},
	{"label": "Season 27", "season": Constants.Season.S27, "available": false, "deck_root": ""},
]

## The S25 XL board's per-tier opponent pools, as deck_root subfolders. Each tier's pool is the
## UNION of the listed folders — the ladder climbs from pure single-pillar decks (Common) through
## every XL build style up to the cross-faction rainbow exploits (Exotic/Tournament):
##   Common     — Pillarmax only
##   Odd        — + Mono-Duo
##   Rare       — + Mono-Trio and cross-guild Duo
##   Exotic     — + Rainbow
##   Tournament — the Exotic pool, played as a bracket
const XL_TIER_POOLS: Dictionary = {
	"common": ["pillarmax"],
	"odd": ["pillarmax", "mono_duo"],
	"rare": ["pillarmax", "mono_duo", "mono_trio", "duo"],
	"exotic": ["pillarmax", "mono_duo", "mono_trio", "duo", "rainbow"],
	"tournament": ["pillarmax", "mono_duo", "mono_trio", "duo", "rainbow"],
}

## Whether a SEASONS page is the DeckXL board. An XL page shares its season's card pool and season
## gate but runs its own bounty track: its StatsMgr tier ids are "xl_"-prefixed (see
## _storage_tier_id) and its opponent pools come from XL_TIER_POOLS instead of a per-tier folder.
static func _is_xl_page(season_index: int) -> bool:
	return bool(SEASONS[season_index].get("xl", false))

## Whether a SEASONS page is the Tutorial (Icons 101) board. Its five posters are the
## TutorialLevels lessons — fixed decks, sequentially unlocked, no bounty track — so every
## rarity-tier question (_is_tier_unlocked, _storage_tier_id, TIER_PREREQS) is bypassed for it.
static func _is_tutorial_page(season_index: int) -> bool:
	return bool(SEASONS[season_index].get("tutorial", false))

## Index into _visible_seasons of the page the board should open on: the first page that is NOT
## the tutorial. The tutorial page is deliberately one Q press to the LEFT of the landing page —
## discoverable, never in the way.
func _default_page_index() -> int:
	for i: int in _visible_seasons.size():
		if not _is_tutorial_page(_visible_seasons[i]):
			return i
	return 0


## Index into _visible_seasons for Icons 101. It is shipped as an available page, but the fallback
## keeps onboarding recoverable if a future product intentionally omits tutorial content.
func _tutorial_page_index() -> int:
	for i: int in _visible_seasons.size():
		if _is_tutorial_page(_visible_seasons[i]):
			return i
	return _default_page_index()

## The tier id a page's tier is RECORDED under: the bare tier id everywhere except an XL page,
## which namespaces it ("common" -> "xl_common") so the XL board runs its own doubled win track
## (StatsMgr.TIER_PREREQS) without touching the standard S25 counters. Only StatsMgr-facing calls
## and the tier_selected emission use this — the bounty-roll dictionaries stay keyed by
## (season_index, bare tier id), which already distinguishes the XL page by its index.
static func _storage_tier_id(season_index: int, tier_id: String) -> String:
	return "xl_" + tier_id if _is_xl_page(season_index) else tier_id


## Whether this binary exported the season a SEASONS entry describes. Applied in
## _compute_visible_seasons on top of `available`; SEASONS itself is never filtered, because
## _live_boards, _visible_seasons and every bounty lookup are keyed by its INDEX.
static func _ships_season_at(index: int) -> bool:
	return BuildProfile.ships_season(int(SEASONS[index].get("season", Constants.Season.S25)))

## Horizontal travel of the slide-in when paging between seasons.
const SEASON_SLIDE_OFFSET: float = 80.0
const SEASON_SLIDE_DURATION: float = 0.18

## Upper cap for the poster title font. The mode name scales up to this to fill the
## poster width and shrinks below it on narrow posters / low resolutions (see
## MenuStyle.autoscale_label), rather than being a fixed size.
const TITLE_FONT_SIZE: int = 84

## Fixed height reserved for the Wins line at the foot of every poster.
const WINS_LINE_HEIGHT: int = 34

## The Wins line's fixed font size. Fixed rather than normalized — every poster's text is the same
## shape ("Wins: NN%"), so there is nothing to reconcile between them.
const WINS_FONT_SIZE: int = 26

## Fixed vertical band the title occupies on every poster. Because the title font is
## autoscaled per-poster (a long word like "Tournament" shrinks more than "Odd"), the
## rendered title heights would otherwise differ and push each poster's rewards to a
## different Y. Reserving a constant band — taller than the largest title — and centering
## the text in it keeps the rewards below aligned row-to-row across all posters.
##
## Was a flat 110. The Wins line (34) and the enlarged card-name caption (+10, see
## PREVIEW_CAPTION_HEIGHT) are both paid for out of THIS band rather than out of the bounty
## picture: the band was deliberate slack around a title that autoscales well below it, and
## shrinking it shifts the picture and everything under it UP by exactly the space the new line
## needs, so the art keeps its full-poster-width square. It is a minimum, not a clamp — a title
## that genuinely needs more height still gets it.
const TITLE_BAND_HEIGHT: int = 110 - WINS_LINE_HEIGHT - 10

## The doubloon reward line's fixed font size and coin diameter. Fixed (not autoscaled) so the
## min/max payouts read at an identical size across every poster.
const DOUBLOON_FONT_SIZE: int = 30
const DOUBLOON_COIN_SIZE: int = 24

## Advertised doubloon-reward bounds, before the tier multiplier. Mirror the floor and
## full-health ceiling of a Campaign win payout (TCGMainController._compute_base_reward
## returns an HP-scaled 15–50); the range shown on a poster is these bounds scaled by the
## tier's multiplier, matching what _award_match_doubloons actually grants.
const BASE_REWARD_MIN: int = 15
const BASE_REWARD_MAX: int = 50

## Per-rarity reward-text colours, indexed to match SlotMachineController.TIER_RARITY_WEIGHTS
## ([Common, Odd, Rare, Exotic] — the same order as the Rarity enum): bronze / silver / gold /
## purple, matching the poster tier palette. Each card-drop percentage is painted in its own
## rarity's colour.
const RARITY_COLORS: Array[Color] = [
	Color("#CD7F32"),  # Common — bronze
	Color("#AAB2BD"),  # Odd — silver
	Color("#E8B923"),  # Rare — gold
	Color("#8E44AD"),  # Exotic — purple
]

## Colours for the two non-card outcomes on the spins line. Neither is a rarity, so neither can
## borrow a RARITY_COLORS entry: a gallery-art win is white and a jackpot is Tournament red (the
## same #C0392B the Tournament poster uses). Both percentages carry no word — the colour is the
## label — so these must match the reel border SlotMachineController settles on for that outcome
## (SlotMachineController.COLLECTABLE_BORDER / JACKPOT_BORDER).
const COLLECTABLE_COLOR: Color = Color.WHITE
const JACKPOT_COLOR: Color = Color("#C0392B")

## "Thick" text-outline thicknesses for the poster title and the reward lines — doubled from
## their previous values (4/3 → 8/6 → here 16/12) so every bordered poster text reads with a
## much heavier black border.
const TITLE_OUTLINE_SIZE: int = 16
const REWARD_OUTLINE_SIZE: int = 12

## The deck-preview crop's faction-coloured border thickness and its caption band height. The
## caption band grew 28 → 38 to carry the enlarged card-name text below; the extra 10 is taken
## out of TITLE_BAND_HEIGHT so the poster's total content height is unchanged.
const PREVIEW_BORDER_WIDTH: int = 6
const PREVIEW_CAPTION_HEIGHT: int = 38

## The bounty card's name caption, beneath its art: font bounds, text-border thickness, and the
## FontVariation embolden amount. Godot has no synthetic bold, so weight comes from the variation
## rather than a separate bold font file (matching UITheme.font_weight's approach).
##
## The caption runs INVERTED against the rest of the poster — black text inside a light border,
## where every other bordered string here is light text inside a black one. The border colour is
## the poster's own text colour, so a locked tier's caption dims with it. The border thinned twice
## after the inversion (20 → 16 → 8): a light outline reads much heavier than a black one at the
## same pixel width, and at 16 it was closing up the counters of the emboldened glyphs.
const CAPTION_FONT_MAX: int = 30
const CAPTION_FONT_MIN: int = 14
const CAPTION_OUTLINE_SIZE: int = 4
const CAPTION_EMBOLDEN: float = 0.7
const CAPTION_TEXT_COLOR: Color = Color.BLACK

## Resolves the directory a (season, tier) draws its opponent decks from: the season's deck_root
## joined with the tier id (e.g. S26 + "rare" → "res://shared/data/decks/s26/rare/"). Decks are
## added to or removed from a tier's playlist purely by moving .tres files between folders — no name
## tags or code changes. Owned here so the next-deck roll lives on the Campaign screen, not in the
## match controller. Returns "" for a season with no deck_root (an unreleased "Coming Soon" season).
func _tier_deck_dir(season_index: int, tier_id: String) -> String:
	var root: String = String(SEASONS[season_index].get("deck_root", ""))
	if root.is_empty():
		return ""
	return root + tier_id + "/"

## The full list of directories a (season, tier) draws its opponent decks from. A normal season
## has exactly one (deck_root + tier id); an XL page unions the XL_TIER_POOLS subfolders for the
## tier, so higher XL tiers face every build style unlocked so far.
func _tier_deck_dirs(season_index: int, tier_id: String) -> Array[String]:
	var out: Array[String] = []
	var root: String = String(SEASONS[season_index].get("deck_root", ""))
	if root.is_empty():
		return out
	if _is_xl_page(season_index):
		for sub: String in XL_TIER_POOLS.get(tier_id, []):
			out.append(root + sub + "/")
	else:
		out.append(root + tier_id + "/")
	return out

## The live poster rows, keyed by SEASONS index → its tiers HBoxContainer. Every page that got built
## registers its row here so a stats change — a met S25 prerequisite, or the Tournament unlock that
## opens the whole S26 board — rebuilds them all in place without leaving the menu. A season with no
## page (a locked, unreleased one) has no entry.
var _live_boards: Dictionary = {}

## The bounty roll: per (season, tier) the AI deck the next match against that bounty will use, plus
## the card_id whose art represents it on the poster. Both dictionaries are keyed by `_key(season,
## tier)`. Rolled in _ready() and re-rolled by reroll_bounties() after every Campaign match, so each
## visit to the board shows a fresh line-up of opponents. The poster art is drawn at random from the
## deck's tier playlist (all of that tier's creatures — see DeckDefinition.get_profile_card_ids) and
## avoids repeating the card it last showed, so the bounties rotate through every creature instead of
## a fixed face.
var _tier_decks: Dictionary = {}
var _tier_card_ids: Dictionary = {}

## Season index of the most recently clicked bounty. Stamped when a poster is pressed so a Tournament
## launch (whose extra rivals the host rolls via roll_tournament_opponent) draws from the same
## season's Tournament deck group the player chose.
var _active_match_season: int = 0

## Builds the dictionary key for a (season index, tier id) bounty entry.
func _key(season_index: int, tier_id: String) -> String:
	return "%d|%s" % [season_index, tier_id]

## The clip viewport that holds the season pages and crops the slide-in.
var _season_area: Control = null

## The SEASONS entries that get a page, as indices into SEASONS, in board order. A season that is
## neither playable (`available`) nor unlocked has NO page at all — Q/E pages straight past it and
## nothing on this screen hints that it exists. That is what keeps the unreleased Season 27 invisible
## until `opensesame` unlocks it, while Season 26 keeps its page and shows its unlock requirement on
## every locked poster. Computed once in _ready(); a mid-session unlock surfaces on the next visit.
var _visible_seasons: Array[int] = []

## One page (subtitle line + bounty board) per entry in _visible_seasons, stacked in _season_area;
## only the active page is visible at a time. Parallel to _visible_seasons, NOT to SEASONS.
var _season_pages: Array[Control] = []

## Index into _visible_seasons / _season_pages of the page currently shown. Map it through
## _visible_seasons to get the SEASONS index everything else is keyed by.
var _active_page: int = 0

## Set before entering the tree by the new-profile onboarding route. Returning players still land
## on the first season board; a player who answered YES lands directly on Icons 101.
var start_on_tutorial_page: bool = false

## True while a season slide tween is running, to swallow further Q/E until it settles.
var _season_sliding: bool = false

## True while a coalesced poster rebuild is already queued for this frame (see _populate_tiers).
var _populate_queued: bool = false

## True when a stats change arrived while this screen was hidden behind a match, so the posters are
## stale and must be rebuilt the next time the board is actually shown.
var _populate_stale: bool = false

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	# Decide which seasons get a page before anything builds one — _build_ui pages over this list.
	_compute_visible_seasons()
	# Onboarding can opt into Icons 101; ordinary visits retain the established Season 25 landing.
	_active_page = _tutorial_page_index() if start_on_tutorial_page else _default_page_index()
	# Roll each bounty's opponent deck before building the posters so they can show the
	# matching deck-preview art.
	_roll_bounties()
	_build_ui()
	# Winning a Campaign match advances the unlock track (including the Tournament gate of
	# 10 Exotic wins); rebuild the posters so the menu reflects it immediately, even while
	# this screen is hidden behind a match.
	_stats().stats_changed.connect(_populate_tiers)
	# ...but coalesced, and deferred entirely while hidden — see _populate_tiers.
	visibility_changed.connect(_on_visibility_changed)
	# Size the season pages to the viewport once it has a real size, and on every resize.
	_season_area.resized.connect(_layout_season_pages)
	_season_area.resized.connect(_refresh_page_arrows)
	_layout_season_pages.call_deferred()

## Pages the bounty board left (Q) / right (E) between seasons, mirroring the CyberGIRL
## triptych. Handled as unhandled input so menu buttons keep first dibs on the event.
func _unhandled_input(event: InputEvent) -> void:
	if _handle_swipe(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("cybergirl_tab_left"):
		_change_season(_active_page - 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_season(_active_page + 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel"):
		# Consumed before leaving: backing out frees this screen, after which get_viewport() is null.
		get_viewport().set_input_as_handled()
		back_requested.emit()

## Fills _visible_seasons: every season that is playable now (`available`) plus any the profile has
## unlocked — intersected with the seasons this BINARY actually shipped. An unreleased season the
## player has not unlocked is dropped entirely rather than shown as "Coming Soon" — a season nobody
## can reach shouldn't advertise itself — and a season the build never exported is dropped for the
## same reason one step earlier. S25 always qualifies, so the list is never empty.
func _compute_visible_seasons() -> void:
	_visible_seasons.clear()
	for i: int in SEASONS.size():
		if not _ships_season_at(i):
			continue
		if bool(SEASONS[i].get("available", false)) or _stats().is_season_unlocked(_season_of(i)):
			_visible_seasons.append(i)

## The Constants.Season a SEASONS page represents.
func _season_of(season_index: int) -> int:
	return int(SEASONS[season_index].get("season", Constants.Season.S25))

func _build_ui() -> void:
	# Outer margins frame the whole screen; the top margin clears the ProfileBar overlay.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 150)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	margin.add_child(column)

	column.add_child(_build_header_line())

	# Season pages live in a clipped viewport so a paged-in board slides in from the side
	# without spilling over the title or back button. It is a plain Control (not a
	# container) so each page can be positioned/sized manually for the slide.
	_season_area = Control.new()
	_season_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_season_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_season_area.clip_contents = true
	column.add_child(_season_area)

	# One page per VISIBLE season — its subtitle line (with Q/E hints) and its bounty board.
	for page_index: int in _visible_seasons.size():
		var page: Control = _build_season_page(_visible_seasons[page_index], page_index)
		page.visible = (page_index == _active_page)
		_season_area.add_child(page)
		_season_pages.append(page)

	# Skinny paging arrows, one per side. Added LAST so they draw over the pages, and parented to
	# the screen root rather than into `column` so they occupy the 48 px outer margin that was
	# already dead space — the bounty posters keep every pixel they had.
	_build_page_arrows()

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu. Its red ✕ is
	# this screen's back control — there is no bottom bar; see ExitButton.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.exit_action = func() -> void: back_requested.emit()
	add_child(profile_bar)


	_refresh_season_caption()

	# Select the first bounty on the opening page, so the board starts with a visible selection
	# and the arrows / D-pad walk it immediately. Deferred: the posters must be in the tree first.
	_focus_first_poster.bind(_active_page).call_deferred()

## Builds one full-viewport season page: a subtitle line (Q-left / E-right hints framing the
## season label) above that season's bounty board. An unavailable season's
## board renders greyed-out "Coming Soon" posters; every board is tracked in _live_boards so it can
## be rebuilt as tiers unlock.
##
## `index` is the SEASONS index (what _live_boards and every bounty lookup is keyed by); `page_index`
## is its position among the VISIBLE pages, which is what the Q/E hints key off — a hidden season
## must not leave a paging arrow pointing at nothing.
func _build_season_page(index: int, page_index: int) -> Control:
	var info: Dictionary = SEASONS[index]

	var page: VBoxContainer = VBoxContainer.new()
	# Name the container after its season (Season25 / Season26 / Season27). The season CAPTION used
	# to live here, which is why paging slid it off the screen with the board; it now sits in the
	# header line above, outside the clipped page viewport, and only its text changes on a page turn.
	page.name = "Season%s" % str(info["label"]).replace("Season ", "")
	page.add_theme_constant_override("separation", 20)

	var board: PanelContainer = PanelContainer.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.add_theme_stylebox_override("panel", _make_board_style())
	page.add_child(board)

	var board_margin: MarginContainer = MarginContainer.new()
	board_margin.add_theme_constant_override("margin_left", 18)
	board_margin.add_theme_constant_override("margin_right", 18)
	board_margin.add_theme_constant_override("margin_top", 18)
	board_margin.add_theme_constant_override("margin_bottom", 18)
	board.add_child(board_margin)

	var tiers_box: HBoxContainer = HBoxContainer.new()
	tiers_box.add_theme_constant_override("separation", 18)
	board_margin.add_child(tiers_box)

	# Register every page's board (live S25/S26 and the "Coming Soon" S27 alike) so a stats change
	# rebuilds them in place. _fill_tiers reads the season's availability and lock state per poster.
	_live_boards[index] = tiers_box
	# The paging arrows line up with this row, so any relayout of it has to move them too.
	tiers_box.resized.connect(_refresh_page_arrows)
	_fill_tiers(tiers_box, index)

	return page

## The screen's one header line: the BOUNTY BOARD title centred in the LEFT half, the active
## season centred in the RIGHT half.
##
## The two halves are a fixed 50/50 split — equal stretch ratios on two plain Controls that carry no
## minimum width of their own, with each label anchored inside its half and clipped. That is what
## makes the requirement "paging must not move the title" hold: the halves cannot resize, so a long
## season name has nowhere to push. Putting both labels in one HBox and letting them size to their
## text would have shifted the title every time the caption changed length.
func _build_header_line() -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)
	line.custom_minimum_size = Vector2(0, HEADER_LINE_HEIGHT)

	var title: Label = Label.new()
	# Gold, not the heading default's white — it matches the season caption beside it and the
	# doubloon amounts the whole board is about. Passed to style_heading rather than overridden
	# afterwards: UITextStandard owns the colour and re-applies it on every resize.
	MenuStyle.style_heading(title, "BOUNTY BOARD", 72, MenuStyle.COIN_GOLD)
	title.clip_text = true
	line.add_child(_header_half(title))

	_season_caption = _make_subtitle_label("", HORIZONTAL_ALIGNMENT_CENTER)
	_season_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_season_caption.clip_text = true
	line.add_child(_header_half(_season_caption))
	return line


## One half of the header line: a plain Control with no minimum size of its own, holding `label`
## stretched across it. The Control is what fixes the 50/50 split — a Label placed directly in the
## HBox would report its text width as a minimum and steal space from the other half.
func _header_half(label: Label) -> Control:
	var half: Control = Control.new()
	half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	half.size_flags_stretch_ratio = 1.0
	half.custom_minimum_size = Vector2(0, HEADER_LINE_HEIGHT)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	half.add_child(label)
	return half


## Repaints the header's season caption for the page now on screen. Called on every page change —
## the caption is the only part of the header that a page turn touches.
func _refresh_season_caption() -> void:
	if _season_caption == null:
		return
	if _active_page < 0 or _active_page >= _visible_seasons.size():
		_season_caption.text = ""
		return
	_season_caption.text = str(SEASONS[_visible_seasons[_active_page]]["label"])


## The subtitle caption: a gold label that expands to fill the space between the paging hints.
func _make_subtitle_label(text: String, align: HorizontalAlignment) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", SUBTITLE_COLOR)
	return label

## A small dim hint label for the Q/E season-paging affordance.
func _make_nav_hint(text: String) -> Label:
	var hint: Label = Label.new()
	hint.text = text
	hint.add_theme_font_size_override("font_size", UITouch.font_px(18))
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return hint

## Stretches every season page to fill the clip viewport and parks the active page at the
## origin. Run after layout (deferred) and on every resize so the pages track the window.
func _layout_season_pages() -> void:
	if _season_area == null:
		return
	for page: Control in _season_pages:
		page.size = _season_area.size
	if _active_page >= 0 and _active_page < _season_pages.size():
		_season_pages[_active_page].position = Vector2.ZERO

## Pages to the VISIBLE page at `target` (an index into _visible_seasons / _season_pages), clamped to
## the valid range (no wrap — like the triptych, the ends are dead stops). The incoming page slides in
## from the side of travel while the outgoing one slides out the opposite way.
func _change_season(target: int) -> void:
	if _season_sliding:
		return
	if target < 0 or target >= _season_pages.size() or target == _active_page:
		return

	var dir: float = 1.0 if target > _active_page else -1.0
	var outgoing: Control = _season_pages[_active_page]
	var incoming: Control = _season_pages[target]
	_active_page = target
	_season_sliding = true
	_refresh_season_caption()
	_refresh_page_arrows()
	# Carry the selection onto the incoming page — leaving it on the page that just slid away
	# would show the white selection frame on a poster the player can no longer see.
	_focus_first_poster(target)

	incoming.size = _season_area.size
	incoming.position = Vector2(dir * SEASON_SLIDE_OFFSET, 0.0)
	incoming.modulate.a = 0.0
	incoming.visible = true

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(incoming, "position:x", 0.0, SEASON_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(incoming, "modulate:a", 1.0, SEASON_SLIDE_DURATION)
	tween.tween_property(outgoing, "position:x", -dir * SEASON_SLIDE_OFFSET, SEASON_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(outgoing, "modulate:a", 0.0, SEASON_SLIDE_DURATION)
	tween.chain().tween_callback(func() -> void:
		outgoing.visible = false
		outgoing.position = Vector2.ZERO
		outgoing.modulate.a = 1.0
		_season_sliding = false
	)

## Selects (focuses) the first unlocked poster on the page at `page_index`, so the white selection
## frame always sits on a bounty the player can see and pick. Locked posters are disabled and
## unfocusable, so they are skipped; a page with none simply keeps the current selection.
## Reads the live poster row out of _live_boards rather than caching poster nodes, so it stays
## correct after _populate_tiers() rebuilds them on a stats change.
func _focus_first_poster(page_index: int) -> void:
	if page_index < 0 or page_index >= _visible_seasons.size():
		return
	var box: Variant = _live_boards.get(_visible_seasons[page_index], null)
	if box == null:
		return
	for child: Node in (box as HBoxContainer).get_children():
		var poster: Button = child as Button
		if poster != null and not poster.disabled:
			poster.grab_focus()
			return

## Dark-grey-bordered stylebox for the bounty board panel.
func _make_board_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.08)
	style.border_color = BOARD_BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	return style

## Requests a rebuild of every registered season's poster row, so a met S25 prerequisite or the S26
## cheat unlock flips a locked poster to playable without leaving the menu.
##
## The request is coalesced, and skipped outright while the board is hidden. Both matter at the end
## of a match: this screen stays in the tree behind the battle (TCGMainController only clears
## `visible`), Godot delivers stats_changed regardless of visibility, and the award path records
## three or four stats in the same frame. Rebuilding every poster on every season page — each one
## 30-60 nodes carrying card art, reward lines and a deck preview, followed by a font-normalise pass
## — three or four times over, for a screen nobody is looking at, was pure cost in exactly the frame
## that was already tearing down a board and raising the results screen.
func _populate_tiers() -> void:
	if not is_visible_in_tree():
		# Nothing to draw for: remember the posters are stale and rebuild when next shown.
		_populate_stale = true
		return
	if _populate_queued:
		return
	_populate_queued = true
	# Deferred, not skipped: Godot flushes the deferred queue before drawing, so the rebuild still
	# lands in THIS frame — just once, after the whole signal burst has settled.
	_run_queued_populate_tiers.call_deferred()

## The coalesced body of _populate_tiers(). Re-checks its guard: this screen can be freed between
## the request and the flush.
func _run_queued_populate_tiers() -> void:
	_populate_queued = false
	_populate_stale = false
	if _live_boards.is_empty():
		return
	for season_index: int in _live_boards:
		_fill_tiers(_live_boards[season_index], season_index)

## Rebuilds the posters when the board comes back into view carrying changes that arrived while it
## was hidden. A board shown with nothing pending does no work.
func _on_visibility_changed() -> void:
	if not _populate_stale or not is_visible_in_tree():
		return
	_populate_tiers()

## (Re)builds one poster per tier into the given season's row. The poster reads its own lock state
## from the season: S25 follows the win-based track (Common always open), S26 is all-or-nothing on
## its cheat unlock, and an unreleased season renders every poster greyed-out as "Coming Soon".
func _fill_tiers(box: HBoxContainer, season_index: int) -> void:
	for child: Node in box.get_children():
		box.remove_child(child)
		child.queue_free()

	# The Tutorial page fields the five lessons instead of the five rarity tiers.
	if _is_tutorial_page(season_index):
		_fill_tutorial_tiers(box, season_index)
		return

	var title_labels: Array = []
	var spins_entries: Array = []
	var wins_labels: Array = []
	for tier: Dictionary in TIERS:
		box.add_child(_build_poster(tier, season_index, title_labels, spins_entries, wins_labels))
	# Normalize every poster's title to one shared, responsive font size so they read at an
	# identical size rather than each autoscaling independently.
	MenuStyle.normalize_label_fonts(title_labels, TITLE_FONT_SIZE, 14)
	# Likewise normalize every poster's spins line to one shared font size — the tiers' spins
	# text differs in length, so fitting each independently would read at different sizes.
	var spins_max: int = maxi(1, int(round(42 * REWARD_TEXT_SCALE)))
	var spins_min: int = maxi(1, int(round(10 * REWARD_TEXT_SCALE)))
	MenuStyle.normalize_richtext_fonts(spins_entries, spins_max, spins_min)

	# The wins line sits directly under the spins line and states the same kind of fact, so the two
	# must read at ONE size. The spins size is not known up front — it is whatever the shared
	# normalization above settled on to fit the narrowest poster — so the wins line adopts it here
	# rather than carrying a fixed size that only matched at one window width. The row is grown to
	# match as well: it is the bottom-most line on the poster, so a font taller than its reserved
	# band spilled over the poster's foot.
	if not spins_entries.is_empty() and not wins_labels.is_empty():
		var spins_rich: RichTextLabel = (spins_entries[0] as Dictionary)["rich"] as RichTextLabel
		var resolved: int = spins_rich.get_theme_font_size("normal_font_size")
		if resolved > 0:
			for lbl: Label in wins_labels:
				lbl.add_theme_font_size_override("font_size", resolved)
				lbl.custom_minimum_size = Vector2(0, maxi(WINS_LINE_HEIGHT, resolved + 6))

## Builds a single bounty poster: a clickable rectangle that fills the board vertically and
## shares the width equally with its siblings (20% each). Content is stacked top-to-bottom as
## the upper-cased mode name (underlined), the full-width card-art square + caption, an expanding
## spacer, and the reward lines pinned to the foot. A locked or coming-soon tier overlays a
## translucent black status band across its centre 20%. `title_labels` collects each poster's
## title so the caller can normalize them to one shared font size.
func _build_poster(tier: Dictionary, season_index: int, title_labels: Array = [], spins_entries: Array = [], wins_labels: Array = []) -> Button:
	var tier_id: String = tier["id"]
	var color: Color = tier["color"]
	var multiplier: float = tier["multiplier"]
	var season_available: bool = bool(SEASONS[season_index].get("available", false))

	# Determine the poster's state up front so styling and content stay in sync. Posters in a
	# not-yet-released season are uniformly greyed-out and never playable. Otherwise the lock state
	# comes from the season: S25 follows the win-based track (Common always open, the rest gated by
	# their prerequisite); a later season is all-or-nothing on its season unlock, so every S26 tier
	# stays locked — reading "Win 25 Exotic matches" — until the S25 board is cleared to Tournament.
	var unlocked: bool = season_available and _is_tier_unlocked(season_index, tier_id)

	var bottom_note: String = ""
	if season_available and not unlocked:
		bottom_note = _unlock_note(season_index, tier_id)

	# The XL board is played with the player's active XL deck — there is no fallback to a 40-card
	# deck. Until one is saved, every XL poster locks with a pointer at the Deck Editor's
	# Standard/XL toggle instead of silently doing nothing when pressed.
	if unlocked and _is_xl_page(season_index) and DeckMgr.get_active_xl_deck() == null:
		unlocked = false
		bottom_note = "Save an XL deck in the Deck Editor"

	var poster: Button = Button.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(0, 300)
	poster.clip_text = true

	_style_poster(poster, color, unlocked)

	if unlocked:
		# Hand the pre-rolled opponent deck — and the exact card whose art this poster is
		# showing — to the host so the match inherits this bounty's chosen deck instead of
		# rolling its own, and the in-match AI face matches the poster the player clicked.
		var opponent_deck: DeckDefinition = _tier_decks.get(_key(season_index, tier_id), null)
		var profile_card_id: StringName = _tier_card_ids.get(_key(season_index, tier_id), &"")
		# Stamp the active season so a Tournament launch rolls its extra rivals from the same
		# season's Tournament deck group (the host calls roll_tournament_opponent right after).
		poster.pressed.connect(func() -> void:
			_active_match_season = season_index
			tier_selected.emit(_storage_tier_id(season_index, tier_id), multiplier, opponent_deck,
				profile_card_id, _season_of(season_index)))
	else:
		poster.disabled = true
		poster.focus_mode = Control.FOCUS_NONE

	# The poster content is drawn in an overlay that ignores the mouse so the whole poster
	# keeps acting as one button, and clips so a wide reward line on a narrow poster never
	# spills over a neighbour.
	var overlay: MarginContainer = MarginContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_theme_constant_override("margin_left", 14)
	overlay.add_theme_constant_override("margin_right", 14)
	overlay.add_theme_constant_override("margin_top", 16)
	overlay.add_theme_constant_override("margin_bottom", 16)
	overlay.clip_contents = true
	_ignore_mouse(overlay)
	poster.add_child(overlay)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	_ignore_mouse(stack)
	overlay.add_child(stack)

	var text_color: Color = Color.WHITE if unlocked else Color(0.62, 0.62, 0.68)

	# Top: the mode name (always upper-case), wrapped in a panel that draws a bottom-border
	# rule beneath it.
	var title_box: PanelContainer = PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", _title_underline_style(text_color))
	_ignore_mouse(title_box)
	stack.add_child(title_box)

	var name_label: Label = Label.new()
	name_label.text = String(tier["label"]).to_upper()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# clip_text keeps the title to one line so it never inflates the poster width; the font
	# size itself is set by the shared normalization pass (see _fill_tiers), not autoscaled
	# per-poster, so every title reads at an identical size.
	name_label.clip_text = true
	# A fixed-height band so the title occupies the same vertical space on every poster,
	# keeping the card art and rewards below aligned row-to-row.
	name_label.custom_minimum_size = Vector2(0, TITLE_BAND_HEIGHT)
	# Title text in the tier's rarity colour with a thick black text border (doubled weight).
	name_label.add_theme_color_override("font_color", color)
	name_label.add_theme_constant_override("outline_size", TITLE_OUTLINE_SIZE)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(name_label)
	title_box.add_child(name_label)
	# Tracked so every poster's title shares one normalized font size (see _fill_tiers).
	title_labels.append(name_label)

	# Middle: the card-art square (full poster width) plus its caption. An unreleased
	# season has no bounty to preview, so it gets nothing here — the spacer below pins the
	# (absent) rewards row to the same baseline as its siblings.
	if season_available:
		stack.add_child(_build_deck_preview(season_index, tier_id, text_color, unlocked))

	# The reward lines take ALL the space the card art leaves and centre themselves in it, rather
	# than being pushed to the poster's foot by a spacer. The board grew a whole row taller when the
	# season caption moved up into the header line, and a foot-pinned rewards block turned that
	# straight into a gap between the art and the numbers.
	#
	# Cross-poster alignment survives: every poster gets the same title band and the same square art,
	# so they all have the same leftover height and their reward lines still land on one line.
	if season_available:
		var rewards: Control = _build_rewards(tier_id, multiplier, text_color, spins_entries, wins_labels)
		rewards.size_flags_vertical = Control.SIZE_EXPAND_FILL
		(rewards as VBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_child(rewards)
	else:
		# No rewards to show on an unreleased season, but the stack still needs something to eat the
		# leftover height or the title and art would stretch to fill it.
		var spacer: Control = Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_ignore_mouse(spacer)
		stack.add_child(spacer)

	# Status band: a translucent black bar across the centre 20% of the poster carrying the
	# state line and (for a locked tier) its unlock requirement. Layered over the content so it
	# reads on top of the card art.
	if not season_available:
		poster.add_child(_build_status_bar("COMING SOON", "", Color(0.7, 0.7, 0.75)))
	elif not unlocked:
		poster.add_child(_build_status_bar("LOCKED", bottom_note, Color(0.9, 0.32, 0.3)))

	return poster

# ---------------------------------------------------------------------------
# Tutorial page (Icons 101) — five lesson posters instead of the rarity tiers
# ---------------------------------------------------------------------------

## Green used by a completed lesson's "✓ COMPLETE" line, and the dim grey of a pending one.
const TUTORIAL_DONE_COLOR: Color = Color("#22CC22")
const TUTORIAL_PENDING_COLOR: Color = Color(0.62, 0.62, 0.68)

## Fixed band heights for the lesson poster's foot: the wrapped what-it-teaches blurb and the
## completion line beneath it (the completion band reuses WINS_LINE_HEIGHT so the tutorial
## posters' feet align with the bounty posters' Wins line across a Q/E page).
const TUTORIAL_BLURB_HEIGHT: int = 58
const TUTORIAL_BLURB_FONT: int = 15

## One poster per TutorialLevels lesson. Lesson one is always playable; every later lesson unlocks
## only after its immediate predecessor is complete, enforcing the left-to-right teaching order.
## The poster foot carries what the lesson teaches and whether this profile has beaten it.
func _fill_tutorial_tiers(box: HBoxContainer, season_index: int) -> void:
	var title_labels: Array = []
	for i: int in TutorialLevels.LEVELS.size():
		box.add_child(_build_tutorial_poster(TutorialLevels.LEVELS[i], i, season_index, title_labels))
	# Same shared-title-size rule as the bounty posters: five labels, one normalized font.
	MenuStyle.normalize_label_fonts(title_labels, TITLE_FONT_SIZE, 14)

## Builds a single lesson poster: the same clickable full-height rectangle as a bounty poster,
## themed in the guild colour of the guild the lesson teaches, with the lesson name up top, the
## fixed trainer-deck face in the middle, and blurb + completion state pinned to the foot.
func _build_tutorial_poster(level: Dictionary, lesson_index: int, season_index: int, title_labels: Array) -> Button:
	var level_id: String = str(level["id"])
	var guild: Constants.GuildFaction = int(level.get("guild", Constants.GuildFaction.IMPERIAL_LEGION)) as Constants.GuildFaction
	var color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.WHITE)
	# The poster keeps the true guild colour on its border/fill, but TEXT in it is floored for
	# legibility — Shadow Legion's near-black paints an unreadable title on a dark poster.
	var title_color: Color = ColorUtil.readable_on_dark(color)
	var completed: bool = _stats().is_tutorial_completed(level_id)
	var unlocked: bool = lesson_index == 0
	if lesson_index > 0:
		var previous_id: String = str((TutorialLevels.LEVELS[lesson_index - 1] as Dictionary)["id"])
		unlocked = _stats().is_tutorial_completed(previous_id)

	var poster: Button = Button.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(0, 300)
	poster.clip_text = true
	poster.disabled = not unlocked
	poster.focus_mode = Control.FOCUS_NONE if not unlocked else Control.FOCUS_ALL
	_style_poster(poster, color, unlocked)

	var opponent_deck: DeckDefinition = _tier_decks.get(_key(season_index, level_id), null)
	var profile_card_id: StringName = _tier_card_ids.get(_key(season_index, level_id), &"")
	if unlocked:
		poster.pressed.connect(func() -> void:
			_active_match_season = season_index
			# multiplier 0.0: a lesson's purse is the FLAT TutorialLevels.COMPLETION_DOUBLOONS,
			# paid by the host's tutorial branch, which never reads this multiplier.
			tier_selected.emit(level_id, 0.0, opponent_deck, profile_card_id, _season_of(season_index)))

	var overlay: MarginContainer = MarginContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_theme_constant_override("margin_left", 14)
	overlay.add_theme_constant_override("margin_right", 14)
	overlay.add_theme_constant_override("margin_top", 16)
	overlay.add_theme_constant_override("margin_bottom", 16)
	overlay.clip_contents = true
	_ignore_mouse(overlay)
	poster.add_child(overlay)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	_ignore_mouse(stack)
	overlay.add_child(stack)

	# Top: the lesson name, underlined — the same band the bounty posters give the tier name.
	var title_box: PanelContainer = PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", _title_underline_style(Color.WHITE))
	_ignore_mouse(title_box)
	stack.add_child(title_box)

	var name_label: Label = Label.new()
	name_label.text = str(level.get("label", level_id)).to_upper()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.custom_minimum_size = Vector2(0, TITLE_BAND_HEIGHT)
	name_label.add_theme_color_override("font_color", title_color)
	name_label.add_theme_constant_override("outline_size", TITLE_OUTLINE_SIZE)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(name_label)
	title_box.add_child(name_label)
	title_labels.append(name_label)

	# Middle: the fixed trainer-deck face (each lesson always previews the same card).
	stack.add_child(_build_deck_preview(season_index, level_id, Color.WHITE, true))

	# The lesson's foot block gets the same treatment as a bounty poster's rewards: it expands into
	# the space the art leaves and centres in it, so the two pages read the same across a Q/E turn.
	var foot: VBoxContainer = VBoxContainer.new()
	foot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 4)
	_ignore_mouse(foot)
	stack.add_child(foot)

	# Foot: what the lesson teaches, then its completion state — the tutorial's stand-in for the
	# bounty posters' reward lines.
	var blurb: Label = Label.new()
	blurb.text = str(level.get("blurb", ""))
	blurb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	blurb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	blurb.clip_text = true
	blurb.custom_minimum_size = Vector2(0, TUTORIAL_BLURB_HEIGHT)
	blurb.add_theme_font_size_override("font_size", UITouch.font_px(TUTORIAL_BLURB_FONT))
	blurb.add_theme_color_override("font_color", SUBTITLE_COLOR)
	blurb.add_theme_constant_override("outline_size", REWARD_OUTLINE_SIZE)
	blurb.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(blurb)
	foot.add_child(blurb)

	# The purse, where a bounty poster carries its payout range. A lesson pays one flat number
	# however hard the trainer fought, so there is no range to show — just the amount and its coin.
	var purse: Control = _doubloon_amount(TutorialLevels.COMPLETION_DOUBLOONS)
	purse.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	foot.add_child(purse)

	var status: Label = Label.new()
	status.text = "✓ COMPLETE" if completed else ("LESSON %d" % (lesson_index + 1) if unlocked else "LOCKED")
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.clip_text = true
	status.custom_minimum_size = Vector2(0, WINS_LINE_HEIGHT)
	status.add_theme_font_size_override("font_size", WINS_FONT_SIZE)
	status.add_theme_color_override("font_color", TUTORIAL_DONE_COLOR if completed else TUTORIAL_PENDING_COLOR)
	status.add_theme_constant_override("outline_size", REWARD_OUTLINE_SIZE)
	status.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(status)
	foot.add_child(status)
	if not unlocked:
		poster.add_child(_build_status_bar(
			"LOCKED", "Complete Lesson %d first" % lesson_index, Color(0.8, 0.8, 0.84)))

	return poster

## Whether a tier on the given season's board is playable. EVERY season now runs the same per-tier
## win-based track (Common always open, each later tier gated by wins in the one before it) on its
## OWN counters — a later season's board used to flip all five posters together the moment the
## season opened, which meant an S26 board arrived fully cleared.
##
## The season gate still comes first: S26's board is reachable only once S25 is cleared through
## Tournament, and then it starts at Common like any other board.
func _is_tier_unlocked(season_index: int, tier_id: String) -> bool:
	var season: int = _season_of(season_index)
	if not _stats().is_season_unlocked(season):
		return false
	return _stats().is_tier_unlocked(_storage_tier_id(season_index, tier_id), season)

## The line shown beneath "LOCKED" on a locked poster: the locked tier's own win prerequisite with
## progress ON THAT SEASON's track, e.g. "Win 5 Odd matches (2/5)".
func _unlock_note(season_index: int, tier_id: String) -> String:
	return _stats().get_unlock_requirement_text(_storage_tier_id(season_index, tier_id), _season_of(season_index))

## Builds the poster's status band: a translucent black bar spanning the full poster width and
## occupying its centre 20% vertically, carrying a two-line message — `line1` (e.g. "LOCKED",
## in `line1_color`) above `line2` (e.g. the unlock requirement). Layered over the poster
## content and mouse-transparent so the whole poster still acts as one button.
func _build_status_bar(line1: String, line2: String, line1_color: Color) -> Control:
	var layer: Control = Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ignore_mouse(layer)

	# Centre 20% of the poster, full width: anchors 0.4–0.6 vertically, 0–1 horizontally.
	var bar: PanelContainer = PanelContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.4
	bar.anchor_bottom = 0.6
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	bar.offset_top = 0.0
	bar.offset_bottom = 0.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.6)
	bar.add_theme_stylebox_override("panel", style)
	_ignore_mouse(bar)
	layer.add_child(bar)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 2)
	_ignore_mouse(vb)
	bar.add_child(vb)

	# Line 1: the state ("LOCKED" / "COMING SOON").
	var l1: Label = Label.new()
	l1.text = line1
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l1.clip_text = true
	l1.add_theme_color_override("font_color", line1_color)
	l1.add_theme_font_size_override("font_size", 24)
	_ignore_mouse(l1)
	vb.add_child(l1)

	# Line 2: the unlock description (blank for a coming-soon poster).
	var l2: Label = Label.new()
	l2.text = line2
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l2.clip_text = true
	l2.add_theme_color_override("font_color", SUBTITLE_COLOR)
	l2.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_ignore_mouse(l2)
	vb.add_child(l2)

	return layer

## Builds the compressed two-line reward block for a poster: the doubloon payout range for a
## win, then the post-win card-slot line (number of spins plus the per-rarity drop odds, each
## percentage tinted its rarity colour). Slot numbers are read straight from
## SlotMachineController so the advertised chances match what it actually rolls — Tournament
## included.
func _build_rewards(tier_id: String, multiplier: float, text_color: Color, spins_entries: Array = [], wins_labels: Array = []) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_theme_constant_override("separation", 4)
	_ignore_mouse(box)

	# Line 1 — doubloon payout range for a win: the HP-scaled base reward (15–50) times this
	# tier's multiplier, split into a left-pinned min, a centered dash, and a right-pinned max.
	var lo: int = int(round(BASE_REWARD_MIN * multiplier))
	var hi: int = int(round(BASE_REWARD_MAX * multiplier))
	box.add_child(_doubloon_reward_line(lo, hi))

	# Line 2 — spins + per-rarity drop odds, collapsed onto one line. Its font is sized by the
	# shared normalization pass in _fill_tiers (so all five posters match), not per-poster.
	box.add_child(_spins_reward_line(tier_id, text_color, spins_entries))

	# Line 3 — how often a spin pays anything at all. Line 2's percentages are conditional on a
	# win, so without this the poster advertised a split of an unstated whole.
	box.add_child(_wins_reward_line(tier_id, text_color, wins_labels))

	return box

## Maps a campaign tier id to the key its reward tables use in SlotMachineController
## (TIER_SPINS / TIER_RARITY_WEIGHTS). Rarity tiers map onto the Rarity enum; Tournament
## maps onto SlotMachineController.TOURNAMENT_TIER, which sits one past it.
func _tier_rarity(tier_id: String) -> int:
	match tier_id:
		"odd":
			return Constants.Rarity.ODD
		"rare":
			return Constants.Rarity.RARE
		"exotic":
			return Constants.Rarity.EXOTIC
		"tournament":
			return SlotMachineController.TOURNAMENT_TIER
		_:
			return Constants.Rarity.COMMON

## Reward text caps are scaled to 80% (reward text reads 20% smaller than its callers
## request) so every reward line shrinks uniformly without touching each call site.
const REWARD_TEXT_SCALE: float = 0.8

## The spins reward line, collapsed onto one row: "Spins: N [c%, o%, r%, e%]" where N is the
## number of post-win reel spins and the bracketed percentages are each spin's per-rarity drop
## odds, each painted in its own rarity's colour (only non-zero rarities are shown). The whole
## line carries a thick black text border. Mixing colours per-segment needs BBCode, so this is
## a RichTextLabel whose tag-free text is registered in `spins_entries` so _fill_tiers can size
## every poster's spins line to one shared font, identical across the row.
func _spins_reward_line(tier_id: String, text_color: Color, spins_entries: Array = []) -> Control:
	var rarity: int = _tier_rarity(tier_id)
	var spins: int = int(SlotMachineController.TIER_SPINS.get(rarity, 1))
	var dim_hex: String = text_color.darkened(0.15).to_html(false)

	# Rebuild the advertised odds from the live loot table, so the poster can never drift from what
	# the machine actually pays. A winning spin is 80% the tier's own rarity, then that tier's
	# collectable chance, and the rest is its ADJACENT rows (a neighbouring rarity, or the jackpot).
	# Tournament pays no collectable, so its white segment drops out on its own.
	var pct_by_rarity: Dictionary = {}
	var own_rarity: int = int(SlotMachineController.TIER_OWN_RARITY.get(rarity, 0))
	pct_by_rarity[own_rarity] = int(round(SlotMachineController.OUTCOME_SAME_TIER * 100.0))
	var jackpot_pct: int = 0
	for row: Array in SlotMachineController.ADJACENT_OUTCOMES.get(rarity, []) as Array:
		if String(row[1]) == "jackpot":
			jackpot_pct += int(row[0])
		else:
			var r: int = int(row[2])
			pct_by_rarity[r] = int(pct_by_rarity.get(r, 0)) + int(row[0])

	# Build the per-rarity percentage segments and a tag-free copy for width measurement.
	var parts: Array[String] = []
	var plain_parts: Array[String] = []
	for i: int in range(RARITY_COLORS.size()):
		var weight: int = int(pct_by_rarity.get(i, 0))
		if weight <= 0:
			continue
		parts.append("[color=#%s]%02d%%[/color]" % [RARITY_COLORS[i].to_html(false), weight])
		plain_parts.append("%02d%%" % weight)
	# Jackpot and collectable ride the same line so the poster advertises the whole table. They are
	# carried by colour alone (Tournament red / white) rather than a "JACKPOT"/"ART" word: on the
	# Exotic and Tournament posters, which are the only two that show them, the words overran the
	# poster's right edge. The colours match the reel borders the slot machine settles on.
	#
	# Order is fixed rather than table-driven: the rarity percentages climb left-to-right, the
	# jackpot follows as the top of that ladder, and the card-art collectable is ALWAYS last. Every
	# tier that pays one pays the same 10%, so pinning it to the right edge gives the reader a fixed
	# landmark rather than a segment that slides around as the rarity rows change.
	if jackpot_pct > 0:
		parts.append("[color=#%s]%02d%%[/color]" % [JACKPOT_COLOR.to_html(false), jackpot_pct])
		plain_parts.append("%02d%%" % jackpot_pct)
	var coll_pct: int = int(round(SlotMachineController.collectable_chance(rarity) * 100.0))
	if coll_pct > 0:
		parts.append("[color=#%s]%02d%%[/color]" % [COLLECTABLE_COLOR.to_html(false), coll_pct])
		plain_parts.append("%02d%%" % coll_pct)
	var bb_sep: String = "[color=#%s], [/color]" % dim_hex
	var body: String = "[color=#%s]Spins: %d  [lb][/color]%s[color=#%s][rb][/color]" % [
		dim_hex, spins, bb_sep.join(parts), dim_hex]

	var ol_open: String = "[outline_size=%d][outline_color=#000000]" % REWARD_OUTLINE_SIZE
	var ol_close: String = "[/outline_color][/outline_size]"

	var rich: RichTextLabel = RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.autowrap_mode = TextServer.AUTOWRAP_OFF
	rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rich.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rich.text = ol_open + body + ol_close
	_ignore_mouse(rich)

	# Register the tag-free text for the shared normalization pass (see _fill_tiers) so every
	# poster's spins line ends up at one identical font size rather than each fitting on its own.
	var plain: String = "Spins: %d  [%s]" % [spins, ", ".join(plain_parts)]
	spins_entries.append({"rich": rich, "plain": plain})
	return rich

## The win-rate line, sitting directly under the spins line: how often a single spin pays out
## anything at all (SlotMachineController.TIER_WIN_CHANCE — 25% on the graded tiers, 50% on
## Tournament). Read straight off the machine's own table, like the spins line, so the poster
## cannot drift from what it rolls. Every percentage on the line ABOVE is conditional on this one.
func _wins_reward_line(tier_id: String, text_color: Color, wins_labels: Array = []) -> Control:
	var rarity: int = _tier_rarity(tier_id)
	var chance: float = float(SlotMachineController.TIER_WIN_CHANCE.get(
		rarity, SlotMachineController.DEFAULT_WIN_CHANCE))

	var label: Label = Label.new()
	label.text = "Wins: %d%%" % int(round(chance * 100.0))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(0, WINS_LINE_HEIGHT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	# Starting size only — _fill_tiers replaces it with the size the spins line settled on, so the
	# two lines match at every window width.
	label.add_theme_font_size_override("font_size", WINS_FONT_SIZE)
	label.add_theme_color_override("font_color", text_color.darkened(0.15))
	label.add_theme_constant_override("outline_size", REWARD_OUTLINE_SIZE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(label)
	wins_labels.append(label)
	return label

## The doubloon payout reward line, split into three parts spanning the poster width: the
## minimum payout pinned to the left, a dash divider centered, and the maximum payout pinned to
## the right. Each payout is its "+N" amount (gold, thick black text border) immediately
## followed by a doubloon coin, so the coin reads as the unit on both the min and the max.
func _doubloon_reward_line(lo: int, hi: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ignore_mouse(row)

	# Min — pinned to the left.
	var min_group: Control = _doubloon_amount(lo)
	min_group.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(min_group)

	var left_gap: Control = Control.new()
	left_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ignore_mouse(left_gap)
	row.add_child(left_gap)

	# Dash divider — centered.
	var dash: Label = Label.new()
	dash.text = "-"
	dash.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	dash.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dash.add_theme_color_override("font_color", Color.WHITE)
	dash.add_theme_constant_override("outline_size", REWARD_OUTLINE_SIZE)
	dash.add_theme_color_override("font_outline_color", Color.BLACK)
	dash.add_theme_font_size_override("font_size", DOUBLOON_FONT_SIZE)
	_ignore_mouse(dash)
	row.add_child(dash)

	var right_gap: Control = Control.new()
	right_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ignore_mouse(right_gap)
	row.add_child(right_gap)

	# Max — pinned to the right.
	var max_group: Control = _doubloon_amount(hi)
	max_group.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(max_group)

	return row

## One doubloon payout segment: the "+N" amount (gold, thick black text border) immediately
## followed by a doubloon coin.
func _doubloon_amount(value: int) -> Control:
	var group: HBoxContainer = HBoxContainer.new()
	group.add_theme_constant_override("separation", 6)
	_ignore_mouse(group)

	var label: Label = Label.new()
	label.text = "+%d" % value
	# No clip_text here: the group is shrink-sized around its content, so clipping would collapse
	# the label to zero width and hide the "+N" entirely, leaving only the coin.
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)
	label.add_theme_constant_override("outline_size", REWARD_OUTLINE_SIZE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_font_size_override("font_size", DOUBLOON_FONT_SIZE)
	_ignore_mouse(label)
	group.add_child(label)

	group.add_child(MenuStyle.make_coin(DOUBLOON_COIN_SIZE))
	return group

## Styles a poster button. Unlocked posters get a dark tinted fill with their themed
## border and lit hover/pressed states. Locked posters keep the same themed border (per
## the requirement that locked buttons show the unlocked colour on their border) but use
## a flat dimmed fill via the disabled stylebox.
func _style_poster(button: Button, color: Color, unlocked: bool) -> void:
	if unlocked:
		var normal: StyleBoxFlat = _poster_style(color.darkened(0.7), color)
		button.add_theme_stylebox_override("normal", normal)

		var hover: StyleBoxFlat = _poster_style(color.darkened(0.55), color.lightened(0.1))
		button.add_theme_stylebox_override("hover", hover)

		var pressed: StyleBoxFlat = _poster_style(color.darkened(0.8), color)
		button.add_theme_stylebox_override("pressed", pressed)

		# FOCUS is "this is the bounty you have selected", and it has to read instantly against four
		# siblings wearing the same tier colours. The old version lifted the border by one shade,
		# which was nearly invisible; this gives the selected poster a white frame at double width
		# over a markedly brighter fill, expanded outward so it visibly lifts off the board.
		# expand_margin grows only the DRAWN box, so neighbours never shift as the selection moves.
		var focus: StyleBoxFlat = _poster_style(color.darkened(0.35), SELECTION_COLOR)
		focus.set_border_width_all(6)
		focus.set_expand_margin_all(5)
		button.add_theme_stylebox_override("focus", focus)
	else:
		# Dimmed fill, but the themed (unlocked) colour is kept on the border.
		var disabled: StyleBoxFlat = _poster_style(Color(0.13, 0.13, 0.16), color)
		button.add_theme_stylebox_override("disabled", disabled)

## Transparent stylebox that draws only a bottom-border rule, used to underline a
## poster's title. The rule takes the title's own colour so it dims with a locked poster.
func _title_underline_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = color
	style.border_width_bottom = 3
	style.content_margin_bottom = 6
	return style

## Builds a poster stylebox with the given fill and border colours.
func _poster_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 8
	style.content_margin_right = 8
	return style

## Builds the poster's deck preview: a square, centre-cropped piece of the next AI deck's card
## art sized to 80% of the poster width and centered, framed in that card's faction primary
## colour with a thick border, captioned beneath with the card's name. Mirrors the in-match AI
## card flash. Locked tiers show the same preview dimmed (the matchup still exists, it just
## isn't playable yet).
func _build_deck_preview(season_index: int, tier_id: String, text_color: Color, unlocked: bool) -> Control:
	var card_id: StringName = _tier_card_ids.get(_key(season_index, tier_id), &"")
	var card: CardDefinition = CardDatabase.get_card(card_id) if card_id != &"" else null
	var faction: Constants.GuildFaction = card.faction if card != null else Constants.GuildFaction.IMPERIAL_LEGION
	var border_color: Color = Constants.GUILD_FILL_COLORS.get(faction, Color.WHITE)

	var block: VBoxContainer = VBoxContainer.new()
	block.add_theme_constant_override("separation", 6)
	_ignore_mouse(block)

	# The square is free-positioned inside a plain holder so it can be sized to the full poster
	# width, spanning the whole row.
	var holder: Control = Control.new()
	holder.size_flags_horizontal = Control.SIZE_FILL
	_ignore_mouse(holder)
	block.add_child(holder)

	var border: PanelContainer = PanelContainer.new()
	border.clip_contents = true
	var bs: StyleBoxFlat = StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0)
	bs.border_color = border_color
	bs.set_border_width_all(PREVIEW_BORDER_WIDTH)
	bs.set_corner_radius_all(6)
	border.add_theme_stylebox_override("panel", bs)
	if not unlocked:
		border.modulate = Color(1, 1, 1, 0.4)
	_ignore_mouse(border)
	holder.add_child(border)

	var tex: Texture2D = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	if tex != null:
		var art: TextureRect = TextureRect.new()
		art.texture = tex
		# KEEP_ASPECT_COVERED fills the square and crops the 756×512 art to its centered
		# square region — no manual region math needed.
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.clip_contents = true
		_ignore_mouse(art)
		border.add_child(art)
	else:
		# Art-less cards fall back to a flat guild-colored square, matching the board's
		# graceful fallback convention.
		var fallback: ColorRect = ColorRect.new()
		fallback.color = Constants.GUILD_COLORS.get(faction, Color(0.08, 0.08, 0.12))
		_ignore_mouse(fallback)
		border.add_child(fallback)

	# Size the square to the full holder width, re-running on every resize so it stays
	# proportional. The holder reserves that height so the caption and rewards sit below the art
	# rather than over it.
	var fit_square: Callable = func() -> void:
		# Guard against running after the poster was rebuilt: `_fill_tiers` queue_frees every
		# block, so a deferred or queued `resized` call can fire once `holder`/`border` are gone
		# (GDScript passes freed captures as null). Bail out rather than touch dead nodes.
		if not is_instance_valid(holder) or not is_instance_valid(border):
			return
		var side: float = holder.size.x
		if not is_equal_approx(holder.custom_minimum_size.y, side):
			holder.custom_minimum_size.y = side
		border.size = Vector2(side, side)
		border.position = Vector2.ZERO
	holder.resized.connect(fit_square)
	fit_square.call_deferred()

	# Caption: the name of the card whose art is shown. Sized up, emboldened, and inverted — black
	# text in a heavy light border, so it reads against the art it sits under.
	var caption: Label = Label.new()
	caption.text = card.card_name if card != null else ""
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.custom_minimum_size = Vector2(0, PREVIEW_CAPTION_HEIGHT)
	caption.add_theme_color_override("font_color", CAPTION_TEXT_COLOR)
	caption.add_theme_constant_override("outline_size", CAPTION_OUTLINE_SIZE)
	caption.add_theme_color_override("font_outline_color", text_color)
	_ignore_mouse(caption)
	block.add_child(caption)
	_embolden_label(caption, CAPTION_EMBOLDEN)
	# Autoscaled AFTER the embolden is queued, so its own deferred fit measures the bold font and
	# a long name still shrinks to the poster width instead of clipping.
	MenuStyle.autoscale_label(caption, CAPTION_FONT_MAX, CAPTION_FONT_MIN)
	return block

## Wraps a label's font in a FontVariation with the given embolden amount — Godot has no synthetic
## bold, so this is how a single label gets weight without shipping a second font file. Deferred
## because get_theme_font() only resolves the INHERITED menu font once the label is in the tree;
## called earlier it would silently substitute the engine default and undo the screen's typography.
func _embolden_label(label: Label, amount: float) -> void:
	var apply: Callable = func() -> void:
		if not is_instance_valid(label):
			return
		var base_font: Font = label.get_theme_font("font")
		# Already emboldened (a re-entrant call would otherwise nest variations, compounding weight).
		if base_font == null or base_font is FontVariation:
			return
		var bold: FontVariation = FontVariation.new()
		bold.base_font = base_font
		bold.variation_embolden = amount
		label.add_theme_font_override("font", bold)
	apply.call_deferred()

# ---------------------------------------------------------------------------
# Bounty roll — the next-deck logic, owned here on the Campaign screen
# ---------------------------------------------------------------------------

## Re-rolls every bounty's opponent deck and rebuilds the live poster row. Called by the host
## (TCGMainController) after each Campaign match so returning to the board shows a fresh
## line-up of opponents.
func reroll_bounties() -> void:
	_roll_bounties()
	_populate_tiers()

## Rolls a fresh opponent for one leg of the Tournament gauntlet: a random deck from the
## last-clicked season's Tournament deck group plus a representative Exotic Icon for the in-match
## identity square. Returns {"deck": DeckDefinition, "card_id": StringName}; deck is null only when
## that Tournament group is empty. Called by the host (TCGMainController) so the five Tournament
## matches face a varied line-up of opponents from the season the player chose.
func roll_tournament_opponent() -> Dictionary:
	var deck: DeckDefinition = _pick_opponent_deck(_active_match_season, "tournament")
	var card_id: StringName = _pick_representative_card(_active_match_season, "tournament", deck) if deck != null else &""
	return {"deck": deck, "card_id": card_id}

## Picks, for every available season and tier, the AI deck its next match will use plus a
## representative card whose art previews it. Each (season, tier) draws from its own deck-group
## folder. Unreleased "Coming Soon" seasons are skipped — they show no preview.
func _roll_bounties() -> void:
	for season_index: int in SEASONS.size():
		# Skip a season this build did not export as well as one that is not released — otherwise the
		# deck-group folders it points at are absent from the pack and every tier warns "no decks".
		if not _ships_season_at(season_index):
			continue
		if not bool(SEASONS[season_index].get("available", false)):
			continue
		# The Tutorial page rolls nothing: each lesson's deck and poster face are FIXED by
		# TutorialLevels. They are written into the same bounty maps so _build_deck_preview and
		# the tier_selected emission read tutorials and bounties identically.
		if _is_tutorial_page(season_index):
			for level: Dictionary in TutorialLevels.LEVELS:
				var level_id: String = str(level["id"])
				_tier_decks[_key(season_index, level_id)] = load(str(level["deck_path"])) as DeckDefinition
				_tier_card_ids[_key(season_index, level_id)] = level.get("profile_card_id", &"")
			continue
		for tier: Dictionary in TIERS:
			var tier_id: String = tier["id"]
			var deck: DeckDefinition = _pick_opponent_deck(season_index, tier_id)
			_tier_decks[_key(season_index, tier_id)] = deck
			_tier_card_ids[_key(season_index, tier_id)] = _pick_representative_card(season_index, tier_id, deck)

## Picks a random AI deck for the given (season, tier) from that tier's deck-group folder. Returns
## null when the tier has no folder or the folder holds no decks.
func _pick_opponent_deck(season_index: int, tier_id: String) -> DeckDefinition:
	var pool: Array[DeckDefinition] = _load_tier_decks(season_index, tier_id)
	if pool.is_empty():
		push_warning("CampaignMain: no decks for season %d tier '%s'" % [season_index, tier_id])
		return null
	return pool[randi() % pool.size()]

## Loads every DeckDefinition .tres from the given (season, tier)'s deck-group directory.
func _load_tier_decks(season_index: int, tier_id: String) -> Array[DeckDefinition]:
	var decks: Array[DeckDefinition] = []
	var dir_paths: Array[String] = _tier_deck_dirs(season_index, tier_id)
	if dir_paths.is_empty():
		push_warning("CampaignMain: no deck directory for season %d tier '%s'" % [season_index, tier_id])
		return decks
	for dir_path: String in dir_paths:
		_append_dir_decks(dir_path, decks)
	return decks

## Appends every DeckDefinition .tres in one directory to `decks`.
func _append_dir_decks(dir_path: String, decks: Array[DeckDefinition]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		push_warning("CampaignMain: cannot open '%s'" % dir_path)
		return
	# Exported builds expose resources as ".tres.remap" stubs, so a directory scan
	# for plain ".tres" matches nothing. Normalize "<name>.tres.remap" back to
	# "<name>.tres" (load() follows the remap) and de-duplicate against any plain
	# ".tres" the editor would also list.
	var names: Dictionary = {}
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			if fname.ends_with(".tres"):
				names[fname] = true
			elif fname.ends_with(".tres.remap"):
				names[fname.trim_suffix(".remap")] = true
		fname = dir.get_next()
	dir.list_dir_end()
	for name: String in names:
		var deck: DeckDefinition = load(dir_path + name) as DeckDefinition
		if deck != null:
			decks.append(deck)

## Picks the card whose art represents a deck on the poster this roll. Rather than always showing
## the deck's first profile card, it draws at random from the tier's full playlist — every Common
## or Odd minion, or every Rare or Exotic Icon, the deck runs (see DeckDefinition.get_profile_card_ids)
## — so the bounties rotate through all of a deck's creatures across visits instead of a fixed face.
## When the playlist has more than one card it avoids repeating the card this tier last showed, so
## the poster visibly changes each time. The playlist is driven by the campaign tier_id (not the
## deck name) so an Exotic/Tournament deck still rotates its Exotic Icons. Returns &"" for an empty
## or null deck; the preview then falls back to a guild-colored square with no caption.
func _pick_representative_card(season_index: int, tier_id: String, deck: DeckDefinition) -> StringName:
	if deck == null or deck.card_ids.is_empty():
		return &""
	var profile_filter: Array = _tier_profile_filter(tier_id)
	var playlist: Array[StringName] = deck.get_profile_card_ids(CardDatabase, profile_filter[0], profile_filter[1])
	if playlist.is_empty():
		return &""
	var pick: StringName = playlist[randi() % playlist.size()]
	# Avoid an immediate repeat so the poster changes each roll; step to the next entry on a clash.
	var prev: StringName = _tier_card_ids.get(_key(season_index, tier_id), &"")
	if playlist.size() > 1 and pick == prev:
		pick = playlist[(playlist.find(pick) + 1) % playlist.size()]
	return pick

## The [rarity, card class] of the creatures a tier's poster rotates through: Common/Odd cycle
## that rarity's minions, Rare cycles Rare Icons, and Exotic — plus Tournament, an Exotic clone —
## cycles Exotic Icons. Drives the deck's profile playlist by the campaign tier rather than the
## deck name, so a themed Exotic/Tournament deck still rotates its Exotic Icons.
func _tier_profile_filter(tier_id: String) -> Array:
	match tier_id:
		"common":
			return [Constants.Rarity.COMMON, Constants.CardClass.MINION]
		"odd":
			return [Constants.Rarity.ODD, Constants.CardClass.MINION]
		"rare":
			return [Constants.Rarity.RARE, Constants.CardClass.ICON]
		_:
			return [Constants.Rarity.EXOTIC, Constants.CardClass.ICON]

## Makes a control (and, by convention, its overlay descendants) transparent to the
## mouse so clicks fall through to the poster button beneath.
func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE


# ---------------------------------------------------------------------------
# Paging arrows + swipe
# ---------------------------------------------------------------------------

## Width of a paging arrow. Deliberately narrow — it lives inside the screen's existing 48 px side
## margin, so it costs the bounty board nothing. UITouch.min_target lifts it to the 48 px touch
## floor on a phone, which still fits that margin exactly.
const ARROW_WIDTH: float = 40.0
## Fallback arrow height, as a fraction of the season area, used only before the poster row has
## been laid out (first frame) or on a page that has no posters at all. Once the row has a real
## rect the arrows copy it exactly — see _refresh_page_arrows().
const ARROW_HEIGHT_RATIO: float = 0.55
## Height of the key-hint band under a paging arrow's glyph, and how far below the button's centre
## it starts. The arrow glyph is centred in a button as tall as a bounty poster, so anchoring the
## hint to the button's FOOT put it hundreds of pixels away from the thing it labels and left it
## hard to read; it sits just under the glyph instead. GLYPH_DROP clears the glyph's descender at
## ARROW_FONT_PX.
const ARROW_HINT_BAND: float = 22.0
const ARROW_HINT_GLYPH_DROP: float = 15.0
## Font size of the arrow glyph itself, so the hint's offset stays correct if this is retuned.
const ARROW_FONT_PX: int = 26
## A horizontal drag must travel at least this far (canvas px) before it counts as a page swipe,
## and must stay within SWIPE_MAX_DRIFT vertically — otherwise a diagonal scroll of the board would
## also flip the page.
const SWIPE_MIN_DISTANCE: float = 90.0
const SWIPE_MAX_DRIFT: float = 70.0

## The header's season caption — the right half of the header line. Its TEXT changes on a page turn;
## nothing about its geometry does. See _build_header_line().
var _season_caption: Label = null

## Full-rect pass-through Control the arrows are anchored inside. See _build_page_arrows().
var _arrow_layer: Control = null
var _arrow_left: Button = null
var _arrow_right: Button = null
## Origin of the touch/drag currently being measured, or null while no drag is in flight.
var _swipe_from: Variant = null

## Builds the two edge arrows. They are plain Buttons so they inherit focus, hover and the touch
## target floor for free.
func _build_page_arrows() -> void:
	# The arrows CANNOT be parented straight to this screen: it is a PanelContainer, and a container
	# force-arranges every child to its own rect, throwing away the anchors an edge-pinned button
	# depends on. So they go inside a plain full-rect Control, which is the one child the container
	# does stretch — and inside a non-container the anchors are honoured again.
	_arrow_layer = Control.new()
	# Pass clicks through everywhere except the buttons themselves, or the layer would eat every
	# press meant for a bounty poster underneath it.
	_arrow_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_arrow_layer)

	_arrow_left = _make_page_arrow("◄", -1, true, "Q")
	_arrow_right = _make_page_arrow("►", 1, false, "E")
	_arrow_layer.add_child(_arrow_left)
	_arrow_layer.add_child(_arrow_right)
	_refresh_page_arrows()

func _make_page_arrow(glyph: String, step: int, on_left: bool, key_hint: String) -> Button:
	var btn: Button = Button.new()
	btn.text = glyph
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(UITouch.min_target(ARROW_WIDTH), 0.0)
	# Anchored to one edge and vertically centred, so the arrows track any window size without
	# taking part in the column's layout at all.
	btn.anchor_left = 0.0 if on_left else 1.0
	btn.anchor_right = 0.0 if on_left else 1.0
	btn.anchor_top = 0.5
	btn.anchor_bottom = 0.5
	btn.grow_horizontal = Control.GROW_DIRECTION_END if on_left else Control.GROW_DIRECTION_BEGIN
	btn.grow_vertical = Control.GROW_DIRECTION_BOTH
	var w: float = UITouch.min_target(ARROW_WIDTH)
	btn.offset_left = 4.0 if on_left else -(w + 4.0)
	btn.offset_right = (w + 4.0) if on_left else -4.0
	btn.pressed.connect(func() -> void: _change_season(_active_page + step))
	_style_page_arrow(btn)

	# The keyboard shortcut, on the control it triggers. It used to sit at the far ends of the
	# subtitle line — the same information, half a screen away from the button it described, and
	# printed twice per page. A child Label rather than a newline in btn.text so the hint can be
	# smaller and dimmer than the arrow, which one Button font size could not do.
	var hint: Label = _make_nav_hint(key_hint)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Anchored to the button's vertical CENTRE — where the glyph is — and dropped just below it,
	# rather than to the button's bottom edge, which on a poster-height button is far off the glyph.
	hint.anchor_left = 0.0
	hint.anchor_right = 1.0
	hint.anchor_top = 0.5
	hint.anchor_bottom = 0.5
	hint.offset_top = ARROW_HINT_GLYPH_DROP
	hint.offset_bottom = ARROW_HINT_GLYPH_DROP + ARROW_HINT_BAND
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hint)
	return btn

func _style_page_arrow(btn: Button) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0.09, 0.09, 0.14, 0.72)
	normal.set_border_width_all(2)
	normal.border_color = SUBTITLE_COLOR.darkened(0.4)
	normal.set_corner_radius_all(6)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.17, 0.17, 0.26, 0.92)
	hover.border_color = SUBTITLE_COLOR
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = Color(0.05, 0.05, 0.08, 0.95)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", normal)
	btn.add_theme_font_size_override("font_size", UITouch.font_px(ARROW_FONT_PX))
	btn.add_theme_color_override("font_color", SUBTITLE_COLOR)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.15))

## Height-tracks the arrows to the ACTIVE PAGE'S BOUNTY POSTER ROW — same top, same bottom, so a
## paging arrow is exactly as tall as the bounty buttons it pages between and lines up with them
## instead of floating at the screen's midpoint. Also hides each arrow at the end of the run,
## mirroring what the Q/E hint labels already do on the subtitle line.
##
## The arrows are anchored at anchor_top = anchor_bottom = 0.5 inside _arrow_layer, so their offsets
## are measured from that layer's vertical MIDPOINT; the row's rect therefore has to be converted
## into the layer's space rather than used raw. Falls back to the old centred fraction of the season
## area for the one frame before the row has been laid out, and re-runs once it has.
func _refresh_page_arrows() -> void:
	if _arrow_left == null or _arrow_right == null or _arrow_layer == null:
		return
	var mid: float = _arrow_layer.global_position.y + _arrow_layer.size.y * 0.5
	var row: Control = _active_poster_row()
	if row != null and row.size.y > 0.0:
		var top: float = row.global_position.y
		for btn: Button in [_arrow_left, _arrow_right]:
			btn.offset_top = top - mid
			btn.offset_bottom = (top + row.size.y) - mid
	else:
		var h: float = 220.0
		if _season_area != null and _season_area.size.y > 0.0:
			h = _season_area.size.y * ARROW_HEIGHT_RATIO
		for btn: Button in [_arrow_left, _arrow_right]:
			btn.offset_top = -h * 0.5
			btn.offset_bottom = h * 0.5
	# A single-page board shows no arrows at all, exactly as it shows no Q/E hints.
	var multi: bool = _season_pages.size() > 1
	_arrow_left.visible = multi
	_arrow_right.visible = multi
	_arrow_left.disabled = _active_page <= 0
	_arrow_right.disabled = _active_page >= _season_pages.size() - 1

## The live poster row (the tiers HBox) of the page currently on screen, or null if there isn't one
## yet. Read out of _live_boards rather than cached, so it survives _populate_tiers() rebuilding the
## posters on a stats change — the HBox itself is built once per page and outlives its children.
func _active_poster_row() -> Control:
	if _active_page < 0 or _active_page >= _visible_seasons.size():
		return null
	return _live_boards.get(_visible_seasons[_active_page], null) as Control

## One-finger horizontal swipe across the board pages.
##
## Handled from _unhandled_input for the same reason Q/E is: a poster button that the finger landed
## on gets first refusal, so tapping a bounty still selects it and only a real drag pages. Screen
## drag events are what a touchscreen sends; a mouse never produces them, so this cannot fire on
## desktop and does not need a platform test.
func _handle_swipe(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_swipe_from = touch.position
		else:
			_swipe_from = null
		return false
	if event is InputEventScreenDrag and _swipe_from != null:
		var drag := event as InputEventScreenDrag
		var delta: Vector2 = drag.position - (_swipe_from as Vector2)
		if absf(delta.y) > SWIPE_MAX_DRIFT:
			_swipe_from = null  # a vertical gesture; stop measuring so it cannot later qualify
			return false
		if absf(delta.x) >= SWIPE_MIN_DISTANCE:
			# Swiping LEFT (negative x) pulls the next page in from the right, matching the
			# direction the page physically travels.
			_change_season(_active_page + (1 if delta.x < 0.0 else -1))
			_swipe_from = null
			return true
	return false
