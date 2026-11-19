## Shared deck/shop shell with core TCG collection, deck validation and authoring policies.
## The side column switches between filters and controls; the centre holds the catalogue.
## The right column hosts the current deck grid or the Shop's shared detail and Buy/Sell actions.
## ProfileBar switches the Deck and Shop views in place. Developer authoring remains core-only.
class_name DeckBuilderController
extends PanelContainer

const DeckShopShell = preload("res://icons_tcg/ui/deck_shop_shell.gd")
var _shell

const DeckSaveWorkflow = preload("res://icons_tcg/scripts/editor/deck_save_workflow.gd")
const PlayerDeckEditingSession = preload("res://icons_tcg/scripts/editor/player_deck_editing_session.gd")
const ShopTransactionService = preload("res://icons_tcg/scripts/shop_transaction_service.gd")

signal back_requested

## Esc-to-back confirmation, driven from _unhandled_input.
## Requests navigation to the Card Editor (the only EditorNavBar view that lives in another scene).
## The Shop, Deck Builder, and Deck Editor tabs are all handled in place; only that cross-scene
## target bubbles up to the host.
signal nav_requested(view: int)

## The four in-scene tabs, all sharing the left-hand card catalogue grid. Deck Builder edits the
## player's custom deck (owned cards); Shop buys/sells cards (full catalogue); Deck Editor is a
## developer tool that edits the shipped DeckDefinition .tres files against the full catalogue;
## Deck Stats is the full-width analytics view (DeckStatsPanel) opened from either editing tab's
## "Deck Stats" button, with the working deck as its live default subject.
enum Tab { DECK_BUILDER, SHOP, DECK_EDITOR, DECK_STATS }

## Which tab the builder opens on (a Tab value). Set by the launcher (e.g. the ProfileBar's Shop
## button, or a Deck Editor nav request) before add_child() so _ready() honours it.
var start_tab: int = Tab.DECK_BUILDER
var start_card_editor: bool = false
var preselect_editor_card_id: StringName = &""

## Roster mode — the form this screen takes when a mini-game (IconsTD, Empire Icon) reuses it.
## The Shop tab is the unchanged Icons & Minions shop; the Deck Builder tab becomes a flat
## distinct-card roster persisted through the roster_get/roster_set
## callables (the game's own save manager), instead of the TCG's 40-card DeckMgr deck; and the
## developer Deck Editor / Card Editor views are hidden. Set these (with the callables) before
## add_child(); they all default to the plain Icons & Minions behaviour when roster_mode is false.
var roster_mode: bool = false
## Reads the persistent roster → Array of card ids. Required in roster mode.
var roster_get: Callable = Callable()
## Writes the persistent roster ← Array of card ids. Required in roster mode.
var roster_set: Callable = Callable()
## Maximum distinct cards; per-class limits default to an Icon-only roster.
var roster_limit: int = 4
## Heading shown for the roster (e.g. "TOWER ROSTER", "HERO DECK").
var roster_title: String = "ROSTER"
var roster_favorites: bool = false
var _favorite_button: Button
## Seasons the roster's Icon pool is scoped to (S25 for both shipping games).
var roster_seasons: Array = [Constants.Season.S25]
var roster_class_limits: Dictionary = {}
var roster_eligibility: Callable = Callable()
var _roster_profile_id: String = ""
var roster_deck_library: Node = null
var _roster_workflow: Node = null
const RosterDeckWorkflow = preload("res://icons_tcg/scripts/editor/roster_deck_workflow.gd")
var game_context: int = DevCheats.Game.ICONS_MINIONS
const RosterRules = preload("res://shared/types/card_roster_rules.gd")

## Deck composition limits enforced by the builder. A legal deck is exactly
## DECK_SIZE cards with at most MAX_ICONS Icons and MAX_MINIONS Minions.
const DECK_SIZE: int = DeckSaveWorkflow.DECK_SIZE
const MAX_ICONS: int = DeckSaveWorkflow.MAX_ICONS
const MAX_MINIONS: int = DeckSaveWorkflow.MAX_MINIONS

## DeckXL mode ("double all deck limits"): the top-bar Standard/XL toggle flips the builder
## between the two deck formats. XL doubles the size and class caps and the COMMON/ODD copy
## caps (RARE/EXOTIC stay at 1 copy per unique card, per Constants.DECK_RULES), and routes
## every save/load/active-deck action at DeckMgr's separate XL deck list.
var _player_deck_session: RefCounted = PlayerDeckEditingSession.new()
## Compatibility facade for existing controls and focused probes. Player draft ownership lives in
## PlayerDeckEditingSession; roster mode continues to use the same visual surface independently.
var _xl_mode: bool:
	get: return _player_deck_session.xl
	set(value): _player_deck_session.set_format(value)
var _xl_toggle_button: Button = null

## The active deck-size limit: DECK_SIZE, doubled in XL mode.
func _deck_size_limit() -> int:
	return DECK_SIZE * 2 if _xl_mode else DECK_SIZE

## The active Icon-count cap: MAX_ICONS, doubled in XL mode.
func _max_icons_limit() -> int:
	return MAX_ICONS * 2 if _xl_mode else MAX_ICONS

## The active Minion-count cap: MAX_MINIONS, doubled in XL mode.
func _max_minions_limit() -> int:
	return MAX_MINIONS * 2 if _xl_mode else MAX_MINIONS

## Buying costs 100% of a card's cost; selling refunds SHOP_SELL_RATIO of it.
const SHOP_SELL_RATIO: float = 0.3
## Shared size for a Buy/Sell button's title AND its doubloon cost — the two are a matched pair.
const SHOP_ACTION_FONT_SIZE: int = 24
## Title size while the Shop is in CARD EDITOR mode. LOAD CARD / SAVE TO MOD are roughly three times
## the character count of BUY / SELL in the same width, so they are set a step smaller to read
## comfortably rather than sitting on the clip threshold. Purely cosmetic: clip_text (see
## _make_shop_action_button) is what actually keeps the column width fixed, so this size can be
## re-tuned freely without any layout consequence.
const SHOP_ACTION_EDITOR_FONT_SIZE: int = 18

## Deck Editor tab: the shipped DeckDefinition .tres directories it browses and writes back to,
## each paired with the label heading its group in the deck picker. Order drives grouping (season
## starter sets, then the rarity pools, then the Exotic/Tournament reward decks).
## Each entry carries the season that owns it, so a build that did not export a season drops its
## groups rather than showing empty headings — see shipped_deck_dirs(), which is what callers use.
const DECK_DIRS: Array = [
	{"path": "res://shared/data/decks/s25_starter_decks/", "label": "S25 Starter Decks", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/s26_starter_decks/", "label": "S26 Starter Decks", "season": Constants.Season.S26},
	{"path": "res://shared/data/decks/common/", "label": "COMMON", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/odd/", "label": "ODD", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/rare/", "label": "RARE", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/exotic/", "label": "EXOTIC", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/tournament/", "label": "TOURNAMENT", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/s26/common/", "label": "S26 COMMON", "season": Constants.Season.S26},
	{"path": "res://shared/data/decks/s26/odd/", "label": "S26 ODD", "season": Constants.Season.S26},
	{"path": "res://shared/data/decks/s26/rare/", "label": "S26 RARE", "season": Constants.Season.S26},
	{"path": "res://shared/data/decks/s26/exotic/", "label": "S26 EXOTIC", "season": Constants.Season.S26},
	{"path": "res://shared/data/decks/s26/tournament/", "label": "S26 TOURNAMENT", "season": Constants.Season.S26},
	# The S25 XL bounty pools (DeckXL mode). Loading one auto-switches the builder to XL format.
	{"path": "res://shared/data/decks/xl/pillarmax/", "label": "XL PILLARMAX", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/xl/mono_duo/", "label": "XL MONO-DUO", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/xl/mono_trio/", "label": "XL MONO-TRIO", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/xl/duo/", "label": "XL DUO", "season": Constants.Season.S25},
	{"path": "res://shared/data/decks/xl/rainbow/", "label": "XL RAINBOW", "season": Constants.Season.S25},
]

## S25's campaign ladder has one authored source per archetype. The sync tool derives these four
## sibling pools from exotic/, so writing them directly is temporary at best: the next sync removes
## out-of-budget Icons and fills the vacated tier buckets again. Keep this list path-specific so S26
## and XL decks (which have different authoring contracts) are not accidentally made read-only.
const S25_GENERATED_DECK_DIRS: Array[String] = [
	"res://shared/data/decks/common/",
	"res://shared/data/decks/odd/",
	"res://shared/data/decks/rare/",
	"res://shared/data/decks/tournament/",
]
const S25_EXOTIC_DECK_DIR: String = "res://shared/data/decks/exotic/"


## DECK_DIRS narrowed to the seasons this BINARY ships. The BUILD axis only, deliberately not the
## profile's unlock state: the Deck Editor is an authoring tool and has always shown every shipped
## deck group regardless of progress. What it must not do is list a group whose .tres files are not
## in the pack at all — the S25 micro build exports no S26 decks.
static func shipped_deck_dirs() -> Array:
	var out: Array = []
	for dir_info: Dictionary in DECK_DIRS:
		if BuildProfile.ships_season(int(dir_info["season"])):
			out.append(dir_info)
	return out

## Top margin that clears the ProfileBar overlay (matches the Mods / Campaign screens).
const TOP_BAR_CLEARANCE: float = ProfileBar.BAR_BOTTOM + 16.0

# UI references
# (_top_controls is gone: the full-width strip it wrapped was retired when the two control rows
# moved into the left column's CONTROLS page — see _setup_top_panel.)
var _deck_controls_row: VBoxContainer = null
var _main_content: HBoxContainer = null
var _left_col: VBoxContainer = null
var _right_col: VBoxContainer = null
# Right-most 20% column hosting the (now vertical) card filter bar.
var _filter_col: PanelContainer = null
var _inventory_browser: CardBrowserController = null
var _deck_grid_browser: CardBrowserController = null
# Inventory/catalogue panel header (mirrors the Current Deck panel): a title, a card-count
# readout beside it, and a double-click hint. Title/hint text switch per tab.
var _inventory_title_label: Label = null
var _inventory_count_label: Label = null
var _inventory_hint_label: Label = null
# Lower-right swappable sections: deck grid (Deck Builder tab) vs Buy/Sell (Shop tab) vs the
# developer deck editor's own deck grid (Deck Editor tab).
var _deck_section: VBoxContainer = null
var _shop_section: VBoxContainer = null
var _editor_section: VBoxContainer = null
# Deck Editor tab: its own small deck grid (a working deck independent of the Deck Builder tab's),
# its count readout, and a transient status line.
var _editor_grid_browser: CardBrowserController = null
var _editor_header: DeckHeader
var _deck_header: DeckHeader
var _editor_status_label: Label = null
# Shop tab: an embedded static card-detail preview, an Owned readout, and the Buy/Sell actions.
var _shop_preview: CardDetailCreaturePanel = null
var _shop_owned_label: Label = null
var _buy_button: PanelContainer = null
## The Buy button's title label, kept so the button can be relabelled UNLOCK when the selected card
## is a locked Exotic Icon whose unlock is for sale. See _refresh_shop_info.
var _buy_title_label: Label = null
var _sell_button: PanelContainer = null
## The Sell button's title label — the counterpart of _buy_title_label, kept so the pair can be
## relabelled LOAD CARD / SAVE TO MOD in the Shop's CARD EDITOR mode. See _set_shop_editor_mode.
var _sell_title_label: Label = null
var _buy_cost_label: Label = null
var _sell_cost_label: Label = null
var _shop_status_label: Label = null

# ---------------------------------------------------------------------------
# Shop CARD EDITOR mode (dev tools only)
# ---------------------------------------------------------------------------
## The Shop doubles as the Card Editor when dev tools are on: the gear chip in the card-detail view's
## top-right corner swaps the card picker grid for the editor's dynamic edit panel, turns itself into
## a red ✕, and relabels BUY / SELL to LOAD CARD / SAVE TO MOD. The Shop keeps its own detail view
## throughout — the editor runs in panel_only mode and mirrors its card into it.
##
## The editor is built LAZILY on first entry (it is a ~3,100-line screen; players who never open it
## never pay for it) and then kept, so toggling back and forth preserves the card being edited.
var _shop_editor: CardEditorController = null
var _shop_editor_mode: bool = false
var _shop_gear: ShopEditorToggle = null
# Card-art SKIN scroller (◀ Skin ▶) under the shop preview — hidden unless the selected
# card has more than one unlocked skin.
var _skin_row: HBoxContainer = null
var _skin_label: Label = null
var _skin_prev_button: Button = null
var _skin_next_button: Button = null
var _deck_name_edit: LineEdit = null
var _deck_count_label: Label = null

## Card ids in the working deck that break a deck-building rule, as a set { id: true }. Recomputed
## on every deck edit by _refresh_deck_grid and read back through _is_deck_card_violating, which is
## the Current Deck grid's red-border predicate.
var _deck_violations: Dictionary = {}

## The Save button's tint while the deck is illegal. It is NOT Button.disabled — see _update_save_gate.
const SAVE_BLOCKED_MODULATE: Color = Color(0.52, 0.52, 0.58)

## Status-line flash used when the player presses a Save button that looks inert: this many
## fade-out/fade-in pulses, each half taking this long.
const STATUS_FLASH_PULSES: int = 3
const STATUS_FLASH_HALF: float = 0.11
var _status_flash_tween: Tween = null
var _clear_button: Button = null
var _saved_decks_dropdown: DeckPickerButton = null
var _save_button: Button = null
var _status_label: Label = null
# Deck Editor tab's controls row (in the top panel, mutually exclusive with the Deck Builder
# controls row): a shipped-deck picker, a deck-name field, and Save-to-.tres / Reload / Clear.
var _editor_controls_row: VBoxContainer = null
var _deck_picker: DeckPickerButton = null
var _editor_deck_name_edit: LineEdit = null
var _editor_save_button: Button = null
var _editor_reload_button: Button = null
var _editor_clear_button: Button = null
# Bottom bar: the shared four-view navigation bar (SHOP / DECK BUILDER / DECK EDITOR / CARD EDITOR
# + BACK). SHOP and DECK BUILDER switch tabs here; the editors bubble up via nav_requested.
var _nav_bar: EditorNavBar = null

# Live "deck identity" pillar strips pinned to the bottom of each editing tab's deck panel (the
# Deck Builder's Current Deck panel and the Deck Editor's), each fed by that tab's own working
# deck — and the Deck Stats tab's full-width analytics panel.
var _pillar_strip: DeckPillarStrip = null
var _editor_pillar_strip: DeckPillarStrip = null
var _stats_panel: DeckStatsPanel = null
## The tab the Deck Stats view was opened from — Back returns there, and its working deck is the
## stats panel's live "Current Deck" source.
var _stats_return_tab: int = Tab.DECK_BUILDER

# Right-click detail preview (Deck Builder tab only): a floating hover-style card panel toggled
# on/off by right-clicking a card. _preview_card_id tracks which card it is currently showing.
var _detail_preview: CardPreviewController = null
var _preview_card_id: StringName = &""
# Any click outside the preview panel dismisses it (_input, which runs ahead of the grids' own
# gui_input). These two remember the card that dismissal was showing and the frame it happened on,
# so the right-click that lands on that SAME card immediately afterwards reads as the toggle-off it
# has always been instead of re-opening the panel it just closed.
var _preview_dismissed_card_id: StringName = &""
var _preview_dismissed_frame: int = -1

# State
var _active_tab: Tab = Tab.DECK_BUILDER
# Deck Builder tab: which of the two grids the selection cursor (glow + arrow keys) drives.
# Inventory by default; TAB swaps to the deck grid and back. The Shop tab has only one grid.
var _active_grid_is_deck: bool = false
## True while the screen has handed the arrows to Godot's own focus walk so the chrome (Save, the
## deck-name field, the side-page chips, the filter checkboxes, the skin scroller) can be reached
## without a mouse. _input owns the arrows and ENTER for the grid cursor, so the two are exclusive.
var _chrome_focus: bool = false
var _selected_card_def: CardDefinition = null
var _deck_card_ids: Array[StringName]:
	get: return _player_deck_session.card_ids
	set(value): _player_deck_session.replace(value)
## Deck names backing the saved-decks dropdown, parallel to its items (dropdown index 0
## is the "Load saved deck…" placeholder, so item N maps to _saved_deck_names[N - 1]).
var _saved_deck_names: Array[StringName] = []

## What picking each dropdown entry DOES, parallel to _saved_deck_names. In XL mode the list is
## two sections: the saved XL decks (ENTRY_LOAD — replace the working deck) and, beneath a
## heading, every saved STANDARD deck (ENTRY_ADD — append its 40 cards to the working deck, the
## one-click way to fuse two small decks into an XL one). ENTRY_HEADING marks the section label
## itself, which is disabled and holds a slot only to keep the two arrays index-aligned.
var _saved_deck_kinds: Array[String] = []

const ENTRY_LOAD: String = "load"
const ENTRY_ADD: String = "add"
const ENTRY_HEADING: String = "heading"

# Deck Editor tab state: its working deck (independent of the Deck Builder's _deck_card_ids), the
# path of the shipped .tres currently loaded for editing (&"" when none), and the picker entries
# parallel to the deck-picker's items (the placeholder and per-group separators carry an empty path).
var _editor_deck_card_ids: Array[StringName] = []
var _editor_deck_path: String = ""
var _editor_picker_entries: Array[Dictionary] = []
var _catalog_refresh_pending: bool = false

func _ready() -> void:
	var gate=preload("res://shared/ui/menu_readiness.gd").begin(self,back_requested.emit)
	await gate.painted()
	if not is_inside_tree() or is_queued_for_deletion():return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	if roster_mode and roster_deck_library != null:
		_roster_workflow = RosterDeckWorkflow.new()
		_roster_workflow.library = roster_deck_library
		_roster_workflow.limit = roster_limit
		_roster_workflow.working_ids = func() -> Array[StringName]: return _deck_card_ids.duplicate()
		_roster_workflow.deck_loaded.connect(_on_roster_deck_loaded)
		_roster_workflow.status_changed.connect(_show_status)
		add_child(_roster_workflow)
		if roster_deck_library.has_signal("progress_changed"):
			roster_deck_library.connect("progress_changed", _refresh_roster_shop)
	await _build_ui()
	if not is_inside_tree() or is_queued_for_deletion():return
	if _roster_workflow != null:
		_roster_workflow.reload_profile()
	if roster_mode:
		_roster_profile_id = ProfileMgr.get_profile_id()
		ProfileMgr.profile_switched.connect(func(_id: String, _username: String) -> void: _reload_roster_profile())
		ProfileMgr.profile_created.connect(func(_username: String) -> void: _reload_roster_profile())
		ProfileMgr.profile_deleted.connect(_reload_roster_profile)
	else:
		_player_deck_session.bind_profile(ProfileMgr.get_profile_id())
		ProfileMgr.profile_switched.connect(_on_player_deck_profile_switched)
		ProfileMgr.profile_created.connect(func(_username: String) -> void:
			_on_player_deck_profile_switched(ProfileMgr.get_profile_id(), _username))
		ProfileMgr.profile_deleted.connect(func() -> void:
			_on_player_deck_profile_switched(ProfileMgr.get_profile_id(), ""))
	if start_card_editor and DevTools.is_card_editor_enabled():
		_set_shop_editor_mode(true)
		if preselect_editor_card_id != &"":
			_shop_editor.request_edit_card(CardDatabase.get_card(preselect_editor_card_id))
	DeckMgr.active_deck_changed.connect(_on_active_deck_changed)
	DeckMgr.deck_profile_changed.connect(_on_deck_profile_changed)
	for changed: Signal in [DevTools.button_visible_changed, DevTools.deck_editor_enabled_changed, DevTools.card_editor_enabled_changed]:
		changed.connect(func(_enabled: bool) -> void: _queue_catalog_refresh())
	DeckMgr.deck_saved.connect(func(_deck: DeckDefinition) -> void: _on_active_deck_changed.call_deferred(&""))
	DeckMgr.xl_deck_saved.connect(func(_deck: DeckDefinition) -> void: _on_active_deck_changed.call_deferred(&""))
	_restore_player_draft()
	gate.finish()


## Esc / pad-B backs out of the builder. Separate from _input (which owns the grid cursor keys):
## cancel belongs in _unhandled_input so a focused text field or dropdown consumes it first.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Escape closes the top-most thing first: while the floating detail preview is up it is what
	# goes away, and only a second press backs out of the builder.
	if _detail_preview != null and _detail_preview.is_preview_visible():
		get_viewport().set_input_as_handled()
		_hide_detail_preview()
		return
	if _right_wrap != null and _right_wrap.is_expanded():
		get_viewport().set_input_as_handled()
		_right_wrap.set_expanded(false)
		return
	# Consumed before request(): confirming frees this overlay, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_on_back_pressed()

## Switches the already-open builder to another tab — used by the host bar when its SHOP / DECK
## button is pressed while this overlay is already up (so the buttons re-target instead of stacking
## a second instance and reloading the catalogue).
func goto_tab(tab: int) -> void:
	_set_active_tab(tab)

## Reads the mini-game's saved roster (via roster_get) into a de-duplicated id list. Empty when no
## source is wired. Used only in roster mode.
func _load_roster() -> Array[StringName]:
	var out: Array[StringName] = []
	if not roster_get.is_valid():
		return out
	var raw: Variant = roster_get.call()
	if raw is Array:
		for v: Variant in raw:
			var sid: StringName = StringName(str(v))
			if sid != &"" and sid not in out:
				out.append(sid)
	return _roster_rules().normalize(out).card_ids

func _roster_rules() -> RefCounted:
	var rules := RosterRules.new()
	rules.seasons = roster_seasons
	rules.total_limit = roster_limit
	rules.class_limits = roster_class_limits.duplicate() if not roster_class_limits.is_empty() \
		else {Constants.CardClass.ICON: roster_limit}
	rules.eligibility = roster_eligibility
	return rules

## A draft belongs to the profile that opened it; switching profiles loads that owner's roster.
func _reload_roster_profile() -> void:
	_roster_profile_id = ProfileMgr.get_profile_id()
	_deck_card_ids = _load_roster()
	if _roster_workflow != null:
		_roster_workflow.reload_profile()
	_hide_detail_preview()
	_refresh_deck_grid()
	_queue_catalog_refresh()
	_show_status("Loaded this profile's roster.", true)

func _on_roster_deck_loaded(deck: DeckDefinition) -> void:
	_deck_card_ids = deck.card_ids.duplicate()
	if _deck_grid_browser != null:
		_refresh_deck_grid()

func _is_roster_card(card_def: CardDefinition) -> bool:
	return _roster_rules().accepts(card_def)

# ---------------------------------------------------------------------------
# Keyboard / controller navigation — arrows or D-pad move the selection cursor,
# TAB swaps grids, ENTER / pad-A activates the selection
# ---------------------------------------------------------------------------

## Drives the selection cursor with the keyboard OR a controller: arrows / the D-pad move the
## highlight within the active grid, TAB swaps which grid is active on the editing tabs, and
## ENTER / the pad's accept button activates the selection — buying on the Shop tab, adding or
## removing a copy on the editing tabs (the input twin of double-click). Handled in _input (ahead
## of the default focus traversal) so a focused tab button can't swallow the arrows — but skipped
## while a text field or dropdown holds focus so they keep their native arrow/TAB behaviour.
func _input(event: InputEvent) -> void:
	if not bool(get_meta("menu_ready",true)):return
	if _roster_workflow != null and _roster_workflow.is_modal_open():
		return
	if (_deck_header != null and _deck_header.is_tray_open()) or (_editor_header != null and _editor_header.is_tray_open()):
		return
	# A click anywhere outside the floating detail preview dismisses it. Handled here (ahead of the
	# grids' gui_input) rather than on the panel itself, which is MOUSE_FILTER_IGNORE and so never
	# sees a click of its own — the panel's rect is tested directly instead.
	if event is InputEventMouseButton and event.is_pressed():
		_dismiss_preview_on_outside_click()

	# CHROME mode hands the screen back to Godot's own focus walk. Everything below this point
	# consumes the arrows and ENTER for the grid cursor, which is precisely why the Save button, the
	# deck-name field, the FILTERS / CONTROLS chips, the filter checkboxes and the Shop tab's skin
	# scroller had no keyboard or pad path at all: the focus traversal that would reach them never
	# ran. Returning early WITHOUT consuming is the whole fix — TAB then walks the chrome natively.
	if _chrome_focus:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_set_chrome_focus(false)
			return
		# Switching tabs from inside the pane can hide whatever held focus, and a focus walk with no
		# owner goes nowhere — which would leave the player in a pane that neither responds nor shows
		# where it is. Re-seed onto the new tab's chrome, or drop back to the grid if it has none.
		if get_viewport().gui_get_focus_owner() == null:
			var reseed: Control = _first_chrome_control()
			if reseed != null:
				reseed.grab_focus()
			else:
				_set_chrome_focus(false)
		return

	# CARD EDITOR mode replaces the card grid with the editor's form, so the grid cursor has nothing
	# to drive and its arrow/ENTER capture would fight the form's own fields and buttons. Stand down
	# entirely and let Godot's focus walk own the pane, exactly as CHROME mode does above. Escape
	# still leaves, which is what the red ✕ does with the mouse.
	if _shop_editor_mode:
		if event.is_action_pressed(&"ui_cancel"):
			get_viewport().set_input_as_handled()
			_set_shop_editor_mode(false)
		return

	var is_key: bool = event is InputEventKey
	# Pad navigation reads the D-pad (button) events only: analog-stick motion events repeat far
	# too fast for a grid cursor.
	if not (is_key or event is InputEventJoypadButton):
		return
	if not event.is_pressed():
		return
	var key: InputEventKey = event as InputEventKey  # null for joypad events

	# Ctrl+S saves the tab being edited. The Save button greys itself but stays pressable
	# (_update_save_gate), so this calls the same handler the button does and lets it produce its own
	# validation status rather than second-guessing the gate here.
	#
	# Deliberately ahead of the text-field guard below: Ctrl+S is not one of LineEdit's own shortcuts,
	# and the moment a player most wants to save is the one right after typing the deck's name.
	if key != null and key.ctrl_pressed and key.keycode == KEY_S and not key.echo:
		if _save_active_tab():
			get_viewport().set_input_as_handled()
		return

	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner is LineEdit or focus_owner is TextEdit or focus_owner is OptionButton:
		return

	# Hand the screen to the chrome (Esc / pad B comes back). See _set_chrome_focus.
	if event.is_action_pressed(&"tcg_deck_focus_chrome"):
		if _set_chrome_focus(true):
			get_viewport().set_input_as_handled()
		return

	# Swap the active grid on the editing tabs (Deck Builder / Deck Editor each have a catalogue grid
	# and a deck grid). The Shop has a single grid and Deck Stats has none, so this does nothing
	# there.
	#
	# Action-matched rather than gated on `event is InputEventKey`, which is what it used to be: that
	# test locked a controller out of the deck grid, and since a copy is removed by activating a card
	# INSIDE that grid, a pad could not remove a card from a deck at all.
	if event.is_action_pressed(&"tcg_deck_swap_grid"):
		if _active_tab != Tab.SHOP and _active_tab != Tab.DECK_STATS:
			_set_active_grid(not _active_grid_is_deck)
			get_viewport().set_input_as_handled()
		return

	# Accept (ENTER / pad A): activate the current selection.
	var accept: bool = false
	if is_key:
		accept = (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER) and not key.echo
	else:
		accept = event.is_action_pressed(&"ui_accept")
	if accept:
		if roster_favorites and focus_owner in [_favorite_button, _save_button, _clear_button]:
			return
		if _activate_selection():
			get_viewport().set_input_as_handled()
		return

	# Directional: walk the active grid's selection cursor (key echo allowed so holding repeats).
	var browser: CardBrowserController = _active_selection_browser()
	if browser == null:
		return
	var dx: int = 0
	var dy: int = 0
	if is_key:
		match key.keycode:
			KEY_LEFT: dx = -1
			KEY_RIGHT: dx = 1
			KEY_UP: dy = -1
			KEY_DOWN: dy = 1
			_: return
	else:
		if event.is_action_pressed(&"ui_left"): dx = -1
		elif event.is_action_pressed(&"ui_right"): dx = 1
		elif event.is_action_pressed(&"ui_up"): dy = -1
		elif event.is_action_pressed(&"ui_down"): dy = 1
		else: return
	browser.move_selection_by(dx, dy)
	get_viewport().set_input_as_handled()

## Activates the keyboard/controller selection: BUY on the Shop tab (when affordable/unlockable),
## and the double-click twin on the editing tabs — the catalogue grid adds a copy to the active
## deck, a deck grid removes one. Returns true when it acted, so the caller marks the event handled.
func _activate_selection() -> bool:
	if _active_tab == Tab.SHOP:
		if _buy_button != null and _buy_button.get_meta("enabled", false):
			_on_buy_pressed()
			return true
		return false
	var browser: CardBrowserController = _active_selection_browser()
	if browser == null:
		return false
	var def: CardDefinition = browser.get_selected_card_def()
	if def == null:
		return false
	if _active_grid_is_deck:
		match _active_tab:
			Tab.DECK_BUILDER:
				_on_deck_card_double_clicked(def)
			Tab.DECK_EDITOR:
				_on_editor_deck_card_double_clicked(def)
			_:
				return false
		return true
	if _active_tab == Tab.DECK_BUILDER or _active_tab == Tab.DECK_EDITOR:
		_on_inventory_card_double_clicked(def)
		return true
	return false

## The grid the keyboard currently drives: the catalogue on the Shop tab, or the inventory / deck
## grid on the Deck Builder tab depending on the TAB toggle.
func _active_selection_browser() -> CardBrowserController:
	if _active_tab == Tab.SHOP:
		return _inventory_browser
	return _active_deck_grid() if _active_grid_is_deck else _inventory_browser

## The deck grid belonging to the current editing tab (the Deck Builder's or the Deck Editor's),
## or null on the Shop tab which has no second grid.
func _active_deck_grid() -> CardBrowserController:
	match _active_tab:
		Tab.DECK_BUILDER:
			return _deck_grid_browser
		Tab.DECK_EDITOR:
			return _editor_grid_browser
		_:
			return null

## Switches which grid owns the selection cursor (glow + arrow keys) on an editing tab, moving the
## highlight to the catalogue or the active tab's deck grid and clearing it on the other.
func _set_active_grid(use_deck: bool) -> void:
	_active_grid_is_deck = use_deck
	if _inventory_browser != null:
		_inventory_browser.set_selection_active(not use_deck)
	var deck_grid: CardBrowserController = _active_deck_grid()
	if deck_grid != null:
		deck_grid.set_selection_active(use_deck)
	_refresh_favorite_action()

## Moves the screen between its two focus panes and returns true when the mode actually changed
## (so the caller only marks the event handled when something happened).
##
## GRID pane: _input drives the card cursor and consumes the arrows / ENTER.
## CHROME pane: _input steps aside and Godot's focus walk drives the Save button, the deck-name
## field, the FILTERS / CONTROLS chips, the filter checkboxes and the Shop tab's skin scroller —
## none of which had any keyboard or pad path while the cursor was swallowing those keys.
##
## Entering focuses the tab's most useful control so the pane is never entered "empty" (a focus walk
## with no focus owner does nothing at all); leaving drops focus so the next arrow press goes back to
## the cursor rather than to whichever chrome control still held it.
func _set_chrome_focus(enable: bool) -> bool:
	if _chrome_focus == enable:
		return false
	if enable:
		var target: Control = _first_chrome_control()
		if target == null:
			return false
		_chrome_focus = true
		# Direct rather than deferred: _first_chrome_control only returns something already visible in
		# the tree, so there is no reason to leave a frame in which the pane is active with nothing
		# focused (the state the re-seed guard in _input exists to recover from).
		target.grab_focus()
		return true
	_chrome_focus = false
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner != null:
		focus_owner.release_focus()
	return true

## The control the CHROME pane starts on: the current tab's Save button when it has one, else the
## deck-name field, else the side-page chips (the Shop and Deck Stats tabs have no save path).
## Anything hidden or unfocusable is skipped, so a tab that shows none of them refuses to enter the
## pane rather than trapping the player in an empty one.
func _first_chrome_control() -> Control:
	var candidates: Array[Control] = []
	if _active_tab == Tab.DECK_EDITOR:
		candidates.append(_editor_save_button)
		candidates.append(_editor_deck_name_edit)
	else:
		candidates.append(_save_button)
		candidates.append(_deck_name_edit)
	candidates.append(_skin_prev_button)
	candidates.append(_filters_tab_btn)
	candidates.append(_controls_tab_btn)
	for candidate: Control in candidates:
		if candidate == null or not is_instance_valid(candidate):
			continue
		if candidate.is_visible_in_tree() and candidate.focus_mode != Control.FOCUS_NONE:
			return candidate
	return null

## Runs the active tab's Save, mirroring what its button does. The Shop and Deck Stats tabs have
## nothing to save, so Ctrl+S is a no-op there and the event stays unhandled.
func _save_active_tab() -> bool:
	if _active_tab == Tab.DECK_EDITOR:
		if _editor_save_button != null and is_instance_valid(_editor_save_button) \
				and _editor_save_button.is_visible_in_tree():
			_on_editor_save_pressed()
			return true
		return false
	if _active_tab == Tab.DECK_BUILDER:
		if _save_button != null and is_instance_valid(_save_button) \
				and _save_button.is_visible_in_tree():
			_on_save_pressed()
			return true
	return false

# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var setup_started := Time.get_ticks_usec()
	_shell = DeckShopShell.new()
	_shell.faction_catalogue = true
	_shell.set_responsive_catalogue_enabled(true)
	add_child(_shell)
	var root_vbox: VBoxContainer = _shell.root_column

	# The controls are BUILT first (the main content's grid refresh reaches for Clear All while it
	# assembles) and MOUNTED afterwards, once the left column that hosts them exists — see
	# _setup_top_panel / _mount_controls.
	_setup_top_panel()
	if not await FrameWorkBudget.checkpoint(self, setup_started): return
	await _setup_main_content(root_vbox)
	if not is_inside_tree() or is_queued_for_deletion():return
	# The Deck Stats tab's full-width analytics panel, a sibling of the three-column layout —
	# shown alone (columns hidden) while that tab is active. Not built in roster mode (a mini-game
	# roster is not a 40-card deck; the audit metrics would mislead there).
	if not roster_mode and start_tab == Tab.DECK_STATS:
		_setup_stats_section(root_vbox)
	# Lift the filters out of the inventory browser (its _ready() built the filter bar) into the
	# shared side column, switching them to a vertical stack to suit the narrow column.
	_relocate_filter_bar()

	# Identical top bar (profile left, Shop button right) overlaid on top of everything. The Shop
	# button is a no-op here — this screen already IS the Shop, so clicking it must not reload.
	# DECK, though, stays live on every tab: this screen owns a Deck Builder tab, so the button
	# switches to it in place instead of stacking a second copy of this screen (and re-loading the
	# card catalogue) over the top.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.game_context = game_context
	profile_bar.roster_favorites = roster_favorites
	profile_bar.shop_navigation_enabled = false
	profile_bar.deck_button_action = _on_profile_bar_deck_pressed
	profile_bar.shop_button_action = _on_profile_bar_shop_pressed
	# The bar's red ✕ leaves the whole card-tooling flow — what the bottom bar's BACK used to do.
	profile_bar.exit_action = _on_back_pressed
	# This screen's own root handler owns Esc (it closes the floating detail preview first).
	profile_bar.escape_enabled = false
	add_child(profile_bar)

	# Floating right-click detail preview, overlaid above everything (it covers the full viewport
	# rect at z_index 100 and ignores mouse input, so it never blocks the grids beneath it).

	# Open on whichever tab the launcher requested (Shop button → Shop, Deck Editor nav → Deck
	# Editor, otherwise Deck Builder).
	_set_active_tab(start_tab)
	_inventory_browser.end_update()

## The two mutually-exclusive deck-controls stacks (the Deck Builder's and the Deck Editor's; one is
## shown per tab, neither on Shop), built into the left column's CONTROLS page.
##
## They used to sit in a full-width strip ABOVE the grids, which cost every tab a band of height for
## controls only one tab could use, and left the Deck Editor's picker / name field / actions spread
## across the top of the screen away from everything they act on. The left column already existed for
## the filters and had room to spare, so it took a second page and these moved into it — see
## _setup_filter_column.
## Builds them UNPARENTED. The main content that follows assembles the grids, and its refresh pass
## reads these buttons (Clear All's enabled state) while it does — so they have to exist first, and
## the left column that hosts them does not exist yet. _mount_controls hangs them once it does.
func _setup_top_panel() -> void:
	# The developer DECK EDITOR / CARD EDITOR chips lead the CONTROLS page, ABOVE both rows rather
	# than inside one of them. They used to be built into the Deck Builder's row — which the Deck
	# Editor tab hides — so the Deck Editor, the one tab a developer is most likely to want to jump
	# to the Card Editor from, showed no navigation at all. Mounted here they are on every tab.
	if not roster_mode:
		_build_nav_bar()
		if _nav_bar != null:
			_nav_bar.set_vertical_layout(CONTROL_BUTTON_HEIGHT)

	_setup_deck_controls_row()
	# The Deck Editor is a TCG-content developer tool — never built in a mini-game's roster builder.
	if not roster_mode:
		_setup_editor_controls_row()

## Hangs the pre-built controls in the left column's CONTROLS page, in reading order: navigation,
## then whichever deck row the active tab shows. Called by _setup_filter_column, the moment that
## page exists.
func _mount_controls() -> void:
	if _controls_host == null:
		return
	if _nav_bar != null:
		_controls_host.add_child(_nav_bar)
		_controls_host.add_child(_make_controls_separator())
	for row: VBoxContainer in [_deck_controls_row, _editor_controls_row]:
		if row != null and (not roster_favorites or row != _deck_controls_row):
			_controls_host.add_child(row)

## Height every control in the left column's CONTROLS page is built at, so the page reads as one
## stack of equals (matching the Card Editor's controls column).
const CONTROL_BUTTON_HEIGHT: int = 40

## A thin rule between control groups in the CONTROLS page.
func _make_controls_separator() -> HSeparator:
	var sep: HSeparator = HSeparator.new()
	sep.add_theme_constant_override("separation", 8)
	return sep

## Lays a control row out for the narrow CONTROLS column: every child spans the full width at the
## shared height, and one shared font size is fitted across the row's buttons.
##
## The rows were authored as horizontal strips whose buttons were SHRINK_CENTER (style_menu_button's
## default) — dropped into a vertical stack that leaves each one centred at its own text width, so a
## column of them reads as ragged bookmarks rather than a set of controls. This normalises them
## instead of re-authoring each button's flags at every call site.
func _normalize_controls_row(row: VBoxContainer) -> void:
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	var buttons: Array = []
	for child: Node in row.get_children():
		var control: Control = child as Control
		if control == null:
			continue
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var button: Button = control as Button
		if button != null:
			button.custom_minimum_size = Vector2(0, UITouch.button_height(CONTROL_BUTTON_HEIGHT))
			button.clip_text = true
			buttons.append(button)
	if not buttons.is_empty():
		MenuStyle.normalize_button_fonts(buttons, 15, 10)

## The deck-name field, Save, and Clear All controls — all the
## deck-management actions, stacked in the left column's CONTROLS page. Shown only on the Deck
## Builder tab.
func _setup_deck_controls_row() -> void:
	_deck_controls_row = VBoxContainer.new()
	_deck_controls_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_controls_row.add_theme_constant_override("separation", 8)

	# Mini-game roster controls optionally use the game-owned named deck library.
	if roster_mode:
		if _roster_workflow != null:
			_roster_workflow.mount_controls(_deck_controls_row)
		var note: Label = Label.new()
		note.text = ("Favorite up to %d fighters to put them first in the picker." % roster_limit) \
			if roster_favorites else "Pick up to %s. Buy more in the Shop." % _roster_rules().limit_description()
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if roster_favorites:
			UITextStandard.attach(note, UITextStandard.Role.CAPTION)
		else:
			note.add_theme_font_size_override("font_size", UITouch.font_px(15))
			note.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_deck_controls_row.add_child(note)

		var actions: BoxContainer = _deck_controls_row
		if roster_favorites:
			actions = HBoxContainer.new()
			_deck_controls_row.add_child(actions)
			_favorite_button = Button.new()
			_favorite_button.text = "Add Favorite"
			_favorite_button.disabled = true
			MenuStyle.style_menu_button(_favorite_button, 15, 0, 40)
			_favorite_button.pressed.connect(_toggle_selected_favorite)
			actions.add_child(_favorite_button)

		_save_button = Button.new()
		_save_button.text = "Save Deck" if _roster_workflow != null else ("Save Favorites" if roster_favorites else "Save Roster")
		MenuStyle.style_menu_button(_save_button, 15, 0, 40)
		MenuStyle.apply_button_palette(_save_button, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
		_save_button.pressed.connect(_on_save_pressed)
		actions.add_child(_save_button)

		_clear_button = Button.new()
		_clear_button.text = "Clear All"
		MenuStyle.style_menu_button(_clear_button, 15, 0, 40)
		MenuStyle.apply_button_palette(_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
		_clear_button.disabled = true
		_clear_button.pressed.connect(_on_clear_pressed)
		actions.add_child(_clear_button)

		if roster_favorites:
			for button: Button in [_favorite_button, _save_button, _clear_button]:
				button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				button.custom_minimum_size = Vector2(0, UITouch.button_height(72))
				button.clip_text = true
				UITextStandard.attach(button, UITextStandard.Role.BODY)
		_normalize_controls_row(_deck_controls_row)
		return

	# Standard/XL format toggle leads the row.
	# Flipping it swaps the saved-deck list (DeckMgr's standard vs XL store) and doubles/halves
	# every builder limit; the working card list is kept so nothing is lost by a stray click.
	_xl_toggle_button = Button.new()
	_xl_toggle_button.text = "Format: Standard"
	_xl_toggle_button.tooltip_text = "Toggle between Standard (40-card) and XL (80-card, doubled limits) decks."
	MenuStyle.style_menu_button(_xl_toggle_button, 15, 0, 40)
	_xl_toggle_button.pressed.connect(_on_xl_toggle_pressed)
	_deck_controls_row.add_child(_xl_toggle_button)

	_deck_name_edit = LineEdit.new()
	_deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_name_edit.placeholder_text = "Custom Deck"
	_deck_name_edit.select_all_on_focus = true
	_deck_name_edit.add_theme_font_size_override("font_size", UITouch.font_px(16))
	# The name is one of the save conditions, so the button's grey has to track it keystroke by
	# keystroke — otherwise typing a name leaves Save looking blocked until the next deck edit.
	_deck_name_edit.text_changed.connect(_on_deck_name_changed)
	_deck_controls_row.add_child(_deck_name_edit)

	# Saved-deck dropdown: selecting an entry loads that deck into the editor.
	_saved_decks_dropdown = DeckPickerButton.new()
	# The shared picker button sizes its face to the deck-header height.
	_saved_decks_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saved_decks_dropdown.item_selected.connect(_on_saved_deck_chosen)
	_saved_decks_dropdown.clip_text = true

	_save_button = Button.new()
	_save_button.text = "Save Deck"
	MenuStyle.style_menu_button(_save_button, 15, 0, 40)
	_save_button.pressed.connect(_on_save_pressed)
	_deck_controls_row.add_child(_save_button)

	var stats_button: Button = Button.new()
	stats_button.text = "Deck Stats"
	stats_button.tooltip_text = "Charts and balance metrics for this deck — and compare it against any other deck."
	MenuStyle.style_menu_button(stats_button, 15, 0, 40)
	stats_button.pressed.connect(_on_deck_stats_pressed)
	_deck_controls_row.add_child(stats_button)

	_clear_button = Button.new()
	_clear_button.text = "Clear All"
	MenuStyle.style_menu_button(_clear_button, 15, 0, 40)
	# Clear All wipes the whole deck — color it red so it reads as destructive.
	MenuStyle.apply_button_palette(_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	_clear_button.disabled = true
	_clear_button.pressed.connect(_on_clear_pressed)
	_deck_controls_row.add_child(_clear_button)

	_normalize_controls_row(_deck_controls_row)

## Filter collapse and deck expansion wrappers carry their columns' stretch ratios.
var _filter_wrap: CollapsiblePanel = null
var _right_wrap: DeckPanelExpander = null

## The left column's two pages (see _setup_filter_column): the catalogue FILTERS it has always
## carried, and the CONTROLS page the deck / editor action rows moved into.
enum SidePage { FILTERS, CONTROLS }
var _side_page: int = SidePage.FILTERS
var _filters_tab_btn: Button = null
var _controls_tab_btn: Button = null
var _filters_page: ScrollContainer = null
var _controls_page: ScrollContainer = null
## The VBox inside the CONTROLS page that the two control rows are parented into.
var _controls_host: VBoxContainer = null

func _setup_main_content(_parent: VBoxContainer) -> void:
	_main_content = _shell.main_content

	# Filter column first so it sits on the far left, with the inventory and deck/shop
	# columns shifted to its right.
	var phase_started := Time.get_ticks_usec()
	_setup_filter_column()
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	await _setup_left_column()
	if not is_inside_tree() or is_queued_for_deletion(): return
	# Browser phases charged their own CPU time; do not charge their suspended wall time.
	if FrameWorkBudget.remaining_us() == 0:
		await get_tree().process_frame
		if not is_inside_tree() or is_queued_for_deletion(): return
	await _setup_right_column()
	if not is_inside_tree() or is_queued_for_deletion(): return
	# Filters retain their slim collapse; the deck panel expands over the inventory.
	# Both wrappers preserve the columns' layout slots and per-tab stretch ratios.
	_filter_wrap = _shell.filter_wrap
	_right_wrap = _shell.detail_wrap
	_right_wrap.expansion_changed.connect(_on_deck_panel_expanded)

## Left column: the shared card grid — owned cards (Deck Builder tab) or the full catalogue
## (Shop tab). Carries its own floating hover preview, the same as the card-battle scenes.
func _setup_left_column() -> void:
	var host_started := Time.get_ticks_usec()
	_left_col = _shell.inventory_column

	# Header mirrors the Current Deck panel: a title with the card count beside it. Both the
	# title and the hint below switch text per tab (Inventory vs the Shop catalogue).
	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_inventory_title_label = Label.new()
	_inventory_title_label.text = "Inventory"
	_inventory_title_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_inventory_title_label.add_theme_color_override("font_color", Color.WHITE)
	_inventory_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_inventory_title_label)

	_inventory_count_label = Label.new()
	_inventory_count_label.text = "(0 cards)"
	UITextStandard.attach(_inventory_count_label, UITextStandard.Role.CAPTION,
		{"base_size": 14, "color": Color(0.7, 0.7, 0.8)})
	_inventory_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_inventory_count_label)

	_left_col.add_child(header)

	_inventory_hint_label = Label.new()
	_inventory_hint_label.text = "(Double-click a card to Add/Remove)"
	UITextStandard.attach(_inventory_hint_label, UITextStandard.Role.CAPTION)
	_left_col.add_child(_inventory_hint_label)

	_inventory_browser = CardBrowserController.create_view()
	_inventory_browser.menu_tiles = true
	_inventory_browser.phased_initialization = true
	_inventory_browser.begin_update()
	_inventory_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — card details show in the Shop tab's embedded preview, and the
	# deck builder reads cards from the grid directly.
	_inventory_browser.set_owns_hover_preview(false)
	_inventory_browser.card_selected.connect(_on_browser_card_selected)
	_inventory_browser.card_double_clicked.connect(_on_inventory_card_double_clicked)
	_inventory_browser.card_right_clicked.connect(_on_card_right_clicked)
	# SYNC: the catalogue's filters, mirrored onto whichever deck panel this tab is showing.
	# Connected on the INVENTORY browser only — it is the panel the filters are pressed on, and
	# the deck panels are what they are applied TO (see _push_filter_sync).
	_inventory_browser.filter_sync_toggled.connect(_on_filter_sync_toggled)
	_inventory_browser.filters_changed.connect(_on_inventory_filters_changed)
	# The browser's own "N cards" count is hidden — the count lives in the panel header beside the
	# title (matching Current Deck), fed by the browser's grid_refreshed signal.
	_inventory_browser.set_count_label_visible(false)
	_inventory_browser.grid_refreshed.connect(_on_inventory_grid_refreshed)
	FrameWorkBudget.charge(host_started)
	_left_col.add_child(_inventory_browser)
	if not await _inventory_browser.wait_initialized(): return
	host_started = Time.get_ticks_usec()
	# No season pin: the shelf carries everything the player has actually reached. The browser's own
	# season gate (_season_visible → StatsMgr.is_season_unlocked) already keeps a locked season and
	# its filter chips invisible, so "all" here means "all UNLOCKED", not "all authored".
	#
	# It used to default to S25, which — beyond narrowing the shop for no stated reason — silently
	# excluded every MOD card: a modded card carries Season.MOD, so an S25 pin filtered the whole
	# installed catalogue back out of the shop the source filter had just let in.
	_inventory_browser.set_season_filter(-1)
	# ...and to ALL SOURCES, so an installed pack's cards are on the shelf beside the shipped ones:
	# the Shop sells modded cards, and a pack enabled while the screen is open brings its cards in
	# live (the browser re-reads its catalogue on ModLoader.mod_enabled_changed). The Source chips —
	# CORE, the orange MODS, and one per pack — are how a player narrows back down.
	#
	# This deliberately reverses the earlier "core only, mods are opt-in" default: a pack whose cards
	# cannot be bought is a pack that does nothing, and hiding them behind a filter most players
	# never press is what made installed content look broken.
	_inventory_browser.set_source_filter("all")
	FrameWorkBudget.charge(host_started)

## Keeps the inventory/catalogue panel's count readout (beside the title) in sync with the
## number of cards currently visible in the grid.
## The deck panel the SYNC toggle mirrors onto for the tab currently shown: the Deck Builder's
## "Current Deck" grid, or the Deck Editor's grid. Null on every other tab (and before the panels
## are built), which is what makes _push_filter_sync a no-op there.
func _sync_target_browser() -> CardBrowserController:
	match _active_tab:
		Tab.DECK_BUILDER:
			return _deck_grid_browser
		Tab.DECK_EDITOR:
			return _editor_grid_browser
		_:
			return null

## Pushes the catalogue's filters onto this tab's deck panel — or clears them when SYNC is off, so
## the panel goes back to showing the whole deck.
func _push_filter_sync() -> void:
	var target: CardBrowserController = _sync_target_browser()
	if target == null or _inventory_browser == null:
		return
	target.apply_filter_state(
		_inventory_browser.get_filter_state() if _inventory_browser.is_filter_sync_enabled() else {})

## Drops any mirrored filters from BOTH deck panels. Called when the tab changes: the panel being
## left keeps its cards, and a filter it can no longer be un-filtered from (the toggle lives on the
## catalogue's filter bar, which the Shop tab does not show SYNC on) would strand cards out of view.
func _clear_filter_sync_targets() -> void:
	for browser: CardBrowserController in [_deck_grid_browser, _editor_grid_browser]:
		if browser != null:
			browser.apply_filter_state({})

## SYNC pressed on the catalogue: mirror its filters onto this tab's deck panel, or lift them.
func _on_filter_sync_toggled(enabled: bool) -> void:
	_push_filter_sync()
	var message: String = ("Deck panel now follows the catalogue filters." if enabled
		else "Deck panel shows the whole deck again.")
	# Each tab has its own status line, and the other one is not on screen.
	if _active_tab == Tab.DECK_EDITOR:
		_show_editor_status(message, true)
	else:
		_show_status(message, true)

## A catalogue filter changed — re-push it if the deck panel is following along.
func _on_inventory_filters_changed() -> void:
	if _inventory_browser != null and _inventory_browser.is_filter_sync_enabled():
		_push_filter_sync()

func _on_inventory_grid_refreshed(card_count: int) -> void:
	if _inventory_count_label != null:
		_inventory_count_label.text = "(%d cards)" % card_count

## Right column: the current deck grid (Deck Builder tab) or the Buy/Sell panel (Shop tab),
## swapped by visibility in _set_active_tab.
func _setup_right_column() -> void:
	_right_col = _shell.detail_column
	var phase_started := Time.get_ticks_usec()
	if start_tab == Tab.DECK_BUILDER:
		await _setup_deck_section(_right_col, true)
		if not is_inside_tree() or is_queued_for_deletion(): return
		phase_started = Time.get_ticks_usec()
	if start_tab == Tab.SHOP:
		_setup_shop_section(_right_col)
	if not await FrameWorkBudget.checkpoint(self, phase_started): return
	phase_started = Time.get_ticks_usec()
	# The Deck Editor tab is a TCG-content developer tool — never built in roster mode.
	if not roster_mode and start_tab == Tab.DECK_EDITOR:
		_setup_editor_section(_right_col)
	FrameWorkBudget.charge(phase_started)

## Far-left 20% column: a bordered panel hosting the card filter bar (reparented in by
## _relocate_filter_bar). The bar wraps its rows to fit this narrow column and scrolls
## vertically only, so nothing spills off the right edge.
func _setup_filter_column() -> void:
	_filter_col = _shell.filter_column
	_filters_tab_btn = _shell.filters_button
	_controls_tab_btn = _shell.controls_button
	_filters_page = _shell.filter_scroll
	_controls_page = _shell.controls_scroll
	_controls_host = _shell.controls_host
	_shell.side_page_changed.connect(_set_side_page)

	_mount_controls()
	_refresh_side_tabs()
	_refresh_controls_tab_visibility()
	# The nav chips appear / vanish with the DevTools toggles while this screen is open, which can
	# empty (or refill) the CONTROLS page — so the tab's visibility has to follow them.
	DevTools.deck_editor_enabled_changed.connect(
		func(_v: bool) -> void: _refresh_controls_tab_visibility.call_deferred())
	DevTools.card_editor_enabled_changed.connect(
		func(_v: bool) -> void: _refresh_controls_tab_visibility.call_deferred())

## One page-tab chip for the left column's FILTERS / CONTROLS switch: equal width, compact, and
## repainted by _refresh_side_tabs to show which page is open.
## Switches the left column between its two pages.
func _set_side_page(page: int) -> void:
	_side_page = page
	if _filters_page != null:
		_filters_page.visible = page == SidePage.FILTERS
	if _controls_page != null:
		_controls_page.visible = page == SidePage.CONTROLS
	_refresh_side_tabs()

## Shows the CONTROLS tab only when that page actually has something in it.
##
## On the SHOP tab neither control row is shown, and the DECK EDITOR / CARD EDITOR chips are hidden
## unless their DevTools toggles are on — so with dev tools off the page is empty, and a tab leading
## to a blank panel is worse than no tab. When it disappears while open, the column falls back to
## FILTERS so the player is never left staring at nothing.
##
## Called on every tab change and whenever a DevTools toggle flips (the chips can appear or vanish
## under a screen that is already open).
func _refresh_controls_tab_visibility() -> void:
	_shell.set_controls_available(false)
	_set_side_page(SidePage.FILTERS)

## Whether `control` puts anything on screen: it must be visible, and — if it is a container — hold
## something that is itself visible content.
##
## The recursion is the point. The EditorNavBar hides its two chips INDIVIDUALLY (each follows its
## own DevTools toggle) while the bar itself stays visible, so a shallow "is this child visible"
## test counts an empty bar as content and the CONTROLS tab never hides. Separators are chrome — a
## page of dividers is still an empty page.
func _has_visible_content(control: Control) -> bool:
	if control == null or not control.visible or control is HSeparator:
		return false
	if control.get_child_count() == 0:
		return true
	for child: Node in control.get_children():
		if _has_visible_content(child as Control):
			return true
	return false

## Paints the open page's tab lit (white text on a lifted fill) and the other dimmed.
func _refresh_side_tabs() -> void:
	_shell.set_side_page(_side_page)

## Deck Builder tab's right panel: a live grid of the cards in the current deck. Double-click
## a card here to remove a copy.
func _setup_deck_section(parent: VBoxContainer, phased: bool = false) -> void:
	var phase_started := Time.get_ticks_usec()
	_deck_section = VBoxContainer.new()
	_deck_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_section.add_theme_constant_override("separation", 4)
	parent.add_child(_deck_section)

	var header: BoxContainer = VBoxContainer.new() if roster_mode else HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 10)

	if _roster_workflow != null:
		_roster_workflow.mount_header(header)
	elif roster_mode:
		var title: Label = Label.new()
		title.text = roster_title if roster_favorites else "Your Roster"
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(title, UITextStandard.Role.HEADER)
		header.add_child(title)
	else:
		_saved_decks_dropdown.custom_minimum_size.y = 64
		_saved_decks_dropdown.size_flags_vertical = Control.SIZE_EXPAND_FILL
		header.add_child(_saved_decks_dropdown)

	if roster_mode:
		_deck_count_label = Label.new()
		_deck_count_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_deck_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITextStandard.attach(_deck_count_label, UITextStandard.Role.STAT, {"keep_color": true})
		header.add_child(_deck_count_label)
	else:
		_deck_header = DeckHeader.new()
		_deck_header.portrait_selected.connect(_on_deck_portrait_selected.bind(false))
		header.add_child(_deck_header)

	_deck_section.add_child(header)
	if not roster_mode:
		header.hide()
		_deck_bar=preload("res://shared/ui/unified_deck_bar.gd").new();_deck_section.add_child(_deck_bar)
		_deck_bar.pressed.connect(_open_unified_config.bind(false))

	if roster_favorites:
		_deck_section.add_child(_deck_controls_row)
	elif roster_mode:
		var hint: Label = Label.new()
		hint.text = "Double-click a card to remove it from your roster."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITextStandard.attach(hint, UITextStandard.Role.CAPTION)
		_deck_section.add_child(hint)


	if phased:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	# The deck grid: a card browser seeded with just the deck's cards (set before it enters
	# the tree so it never instantiates the full catalogue). No filter bar — a deck is small.
	_deck_grid_browser = CardBrowserController.create_view()
	_deck_grid_browser.menu_tiles = true
	_deck_grid_browser.set_builtin_filters_enabled(false)
	_deck_grid_browser.set_card_source([])
	_deck_grid_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_grid_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — the deck grid is a plain editing surface.
	_deck_grid_browser.set_owns_hover_preview(false)
	_deck_grid_browser.card_double_clicked.connect(_on_deck_card_double_clicked)
	_deck_grid_browser.card_right_clicked.connect(_on_card_right_clicked)
	# Clicking a deck card makes the deck grid the active selection grid (mouse mirrors TAB).
	_deck_grid_browser.card_selected.connect(_on_deck_grid_card_selected)
	# Red borders on the cards that are keeping this deck from saving. Set once — the predicate reads
	# _deck_violations, which _refresh_deck_grid recomputes on every edit.
	_deck_grid_browser.set_violation_predicate(_is_deck_card_violating)
	_deck_section.add_child(_deck_grid_browser)
	_deck_grid_browser.set_filter_bar_visible(false)
	_deck_grid_browser.set_count_label_visible(false)
	# Size deck cards to fit 4 across this 40%-wide panel.
	_deck_grid_browser.set_target_columns(4)

	if phased:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()

	_status_label = Label.new()
	# keep_color: status messages carry their own success/error colour.
	UITextStandard.attach(_status_label, UITextStandard.Role.CAPTION,
		{"base_size": 12, "keep_color": true})
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size.y = 26
	_deck_section.add_child(_status_label)

	# The live pillar readout is pinned to the bottom of the deck panel, right under the cards it
	# describes. Not built in roster mode — a mini-game roster is not a 40-card deck, so the
	# balance-audit pillars would be measuring the wrong thing.
	if not roster_mode:
		_pillar_strip = DeckPillarStrip.new()
		_deck_section.add_child(_pillar_strip);_pillar_strip.hide()


	if phased:
		if not await FrameWorkBudget.checkpoint(self, phase_started): return
		phase_started = Time.get_ticks_usec()


	# Roster mode seeds the working list from the game's saved roster; TCG mode lists saved decks and
	# opens on the player's ACTIVE deck rather than an empty grid — editing the deck you actually play
	# is the common case, so it should cost no dropdown trip. With no active deck (a fresh profile)
	# this falls through to the empty grid + "Load saved deck…" prompt exactly as before.
	if roster_mode:
		_deck_card_ids = _load_roster()
	else:
		_refresh_saved_decks_dropdown()
		var active_deck: DeckDefinition = DeckMgr.get_active_deck()
		if active_deck != null:
			_apply_loaded_deck(active_deck)
	_refresh_deck_grid()
	if phased: FrameWorkBudget.charge(phase_started)

## Shop tab's right panel, top to bottom: an embedded card-detail preview filling the remaining
## space, an "Owned: N" readout directly above the tall Buy / Sell buttons (each with a doubloon-
## cost subtitle), and a transient status line.
var _shop_scroll: ScrollContainer

func _setup_shop_section(parent: VBoxContainer) -> void:
	_shop_section = VBoxContainer.new()
	_shop_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_section.add_theme_constant_override("separation", 8)

	# Card-detail preview — the same panel the hover preview used, now embedded here. Wrapped in
	# an AspectRatioContainer so it keeps the 5:7 portrait shape while filling the spare space.
	# A plain Control wrapper, because the corner chip below cannot live inside either the
	# AspectRatioContainer or the CardDetailCreaturePanel: both are Containers, and a Container lays
	# every child out into its own content rect regardless of the child's anchors. Inside a bare
	# Control, anchors and explicit positions are honoured.
	var preview_wrap: Control = Control.new()
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_wrap.custom_minimum_size.y = 280
	_shop_section.add_child(preview_wrap)

	# Fixed card canvas: font/container minimums cannot feed back into the allocated
	# shop column. Scale the artwork uniformly; surrounding controls stay UI-sized.
	var preview_aspect := Control.new()
	preview_aspect.size = Vector2(500,700)
	preview_wrap.add_child(preview_aspect)
	_shop_preview = CardDetailCreaturePanel.new()
	_shop_preview.asynchronous_artwork = true
	_shop_preview.visible = false
	preview_aspect.add_child(_shop_preview)
	_shop_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shop_preview.scale_to_height(700)
	var fit_preview := func() -> void:
		var factor := maxf(0.01,minf(preview_wrap.size.x/500.0,preview_wrap.size.y/700.0))
		preview_aspect.scale = Vector2.ONE * factor
		preview_aspect.position = (preview_wrap.size - Vector2(500,700)*factor)*0.5
		_sync_shop_gear_position()
	preview_wrap.resized.connect(fit_preview)
	fit_preview.call_deferred()

	# CARD EDITOR chip, pinned to the CARD's top-right corner — not the wrapper's. The card is
	# aspect-fitted and so is letterboxed inside the wrapper; anchoring to the wrapper would float the
	# chip off the card's edge on any window shape where the fit leaves a margin.
	#
	# Dev-tools only, gated on the GRANULAR Card Editor flag (the aggregate is_dev_tools_enabled()
	# requires all three tools on, so a player who enabled only this one would never see the chip),
	# and re-read live on card_editor_enabled_changed so it follows a toggle — including a profile
	# switch, which reloads the flags — while the screen is open.
	_shop_gear = ShopEditorToggle.new()
	_shop_gear.toggled_editor.connect(_on_shop_gear_toggled)
	preview_wrap.add_child(_shop_gear)
	_shop_preview.resized.connect(_sync_shop_gear_position)
	preview_wrap.resized.connect(_sync_shop_gear_position)
	_shop_gear.resized.connect(_sync_shop_gear_position)
	_sync_shop_gear_position()
	_refresh_shop_gear_visibility()
	DevTools.card_editor_enabled_changed.connect(
		func(_enabled: bool) -> void: _refresh_shop_gear_visibility())

	# Card-art SKIN scroller (◀ Skin ▶). Lets the player flip the preview between the Default art
	# and any unlocked skin (Beach, Halloween, …). Skins change ART ONLY.
	# Hidden until the selected card actually has more than one selectable skin.
	_skin_row = HBoxContainer.new()
	_skin_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_skin_row.add_theme_constant_override("separation", 8)
	_skin_row.visible = false

	_skin_prev_button = Button.new()
	_skin_prev_button.text = "◀"
	_skin_prev_button.custom_minimum_size = Vector2(UITouch.min_target(32.0), UITouch.button_height(0))
	_skin_prev_button.pressed.connect(_on_skin_cycle.bind(-1))
	_skin_row.add_child(_skin_prev_button)

	_skin_label = Label.new()
	_skin_label.text = "Skin: Default"
	_skin_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skin_label.custom_minimum_size = Vector2(120, 0)
	_skin_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_skin_label.add_theme_color_override("font_color", Color.WHITE)
	_skin_row.add_child(_skin_label)

	_skin_next_button = Button.new()
	_skin_next_button.text = "▶"
	_skin_next_button.custom_minimum_size = Vector2(UITouch.min_target(32.0), UITouch.button_height(0))
	_skin_next_button.pressed.connect(_on_skin_cycle.bind(1))
	_skin_row.add_child(_skin_next_button)

	_shop_section.add_child(_skin_row)

	# "Owned: N" — sits directly above the Buy / Sell buttons.
	_shop_owned_label = Label.new()
	_shop_owned_label.text = "Owned: 0"
	_shop_owned_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_shop_owned_label.add_theme_color_override("font_color", Color.WHITE)
	_shop_owned_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_section.add_child(_shop_owned_label)

	# Tall Buy / Sell buttons (green Buy, red Sell), each with a doubloon-cost subtitle + coin.
	var button_row: HBoxContainer = HBoxContainer.new()
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("separation", 8)

	var buy: Array = _make_shop_action_button("BUY", Color("#2E8B2E"), _on_buy_pressed)
	_buy_button = buy[0]
	_buy_cost_label = buy[1]
	_buy_title_label = buy[2]
	button_row.add_child(_buy_button)

	var sell: Array = _make_shop_action_button("SELL", Color("#A02323"), _on_sell_pressed)
	_sell_button = sell[0]
	_sell_cost_label = sell[1]
	_sell_title_label = sell[2]
	button_row.add_child(_sell_button)

	_shop_section.add_child(button_row)

	_shop_status_label = Label.new()
	# keep_color: status messages carry their own success/error colour.
	UITextStandard.attach(_shop_status_label, UITextStandard.Role.CAPTION,
		{"base_size": 12, "keep_color": true})
	_shop_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shop_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shop_status_label.custom_minimum_size.y = 26
	_shop_section.add_child(_shop_status_label)

	_shop_scroll = ScrollContainer.new()
	_shop_scroll.name = "ShopDetailScroll"
	_shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_shop_scroll.follow_focus = true
	_shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(_shop_scroll)
	_shop_scroll.add_child(_shop_section)

## A tall Buy/Sell action button: a clickable PanelContainer with a big title and, beneath it, a
## smaller cost line (number + gold-with-black-border coin). Returns [panel, cost_label] so the
## caller can update the cost and wire enablement. on_press fires only while the button is enabled.
func _make_shop_action_button(title: String, base_color: Color, on_press: Callable) -> Array:
	return DeckShopShell.make_shop_action(title, base_color, on_press)

func _paint_shop_button(panel: PanelContainer, hovering: bool) -> void:
	DeckShopShell.paint_shop_action(panel, hovering)

## Enables/disables a Buy/Sell button (repainting it to match).
func _set_shop_button_enabled(panel: PanelContainer, enabled: bool) -> void:
	panel.set_meta("enabled", enabled)
	_paint_shop_button(panel, false)

# ---------------------------------------------------------------------------
# Shop CARD EDITOR mode
# ---------------------------------------------------------------------------

## Inset of the CARD EDITOR chip from the detail view's top-right corner.
const GEAR_CHIP_MARGIN: float = 8.0
## LOAD CARD reuses the Buy green; SAVE TO MOD takes the project's established mod-content orange
## (MenuStyle.MOD_ORANGE — the same colour the standalone Card Editor's "Save Mod" button carries),
## deliberately NOT the Sell red, because it writes rather than destroys.
const SHOP_LOAD_COLOR: Color = Color("#2E8B2E")

## Shows the CARD EDITOR chip only while the Card Editor dev tool is enabled. Leaving editor mode is
## forced when the tool is switched off underneath it, so the Shop can never be stranded in a mode
## whose entry point has vanished.
func _refresh_shop_gear_visibility() -> void:
	if _shop_gear == null:
		return
	var allowed: bool = DevTools.is_card_editor_enabled()
	_shop_gear.visible = allowed
	if not allowed and _shop_editor_mode:
		_set_shop_editor_mode(false)


## Places the chip at the top-right of the CARD, following the aspect-fitted preview rather than the
## wrapper it shares. Driven by the resize signals of every rect involved; the write is idempotent so
## the resized it triggers on the chip settles instead of looping.
func _sync_shop_gear_position() -> void:
	if _shop_gear == null or _shop_preview == null:
		return
	var card: Rect2 = Rect2(_shop_preview.position, _shop_preview.size)
	var aspect: Control = _shop_preview.get_parent() as Control
	if aspect != null:
		card.position = card.position * aspect.scale + aspect.position
		card.size *= aspect.scale
	var chip: Vector2 = _shop_gear.size
	var target: Vector2 = Vector2(
		card.position.x + card.size.x - chip.x - GEAR_CHIP_MARGIN,
		card.position.y + GEAR_CHIP_MARGIN)
	if not _shop_gear.position.is_equal_approx(target):
		_shop_gear.position = target


func _on_shop_gear_toggled(want_editor: bool) -> void:
	_set_shop_editor_mode(want_editor)


## Swaps the Shop between browsing and CARD EDITOR mode.
##
## The card picker grid (left column) hides and the editor's dynamic edit panel takes its place; the
## Shop's own detail view, skin scroller and status line stay exactly where they are. Nothing is
## rebuilt on either crossing — the browser keeps its selection, filters and scroll position because
## it is only hidden, and the editor keeps the card being edited because it is only hidden too.
func _set_shop_editor_mode(enabled: bool) -> void:
	if _shop_editor_mode == enabled:
		return
	_shop_editor_mode = enabled

	if enabled and _shop_editor == null:
		_shop_editor = CardEditorController.new()
		# panel_only implies embedded: no ProfileBar, no nav bar, no controls COLUMN, no second card
		# preview — just the dynamic edit panel, in the space the picker grid occupied. The column's
		# actions are not lost: panel_only builds a compact action bar under the form carrying the
		# seven the Shop does not surface itself (Save to Core, Summary, Reload, + New, Clear All,
		# Delete, and the save-status line). Load card / Save Mod stay the Shop's own two buttons.
		_shop_editor.panel_only = true
		_shop_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_shop_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_shop_editor.preview_card_changed.connect(_on_shop_editor_card_changed)
		_left_col.add_child(_shop_editor)

	if _inventory_browser != null:
		_inventory_browser.visible = not enabled
	if _shop_editor != null:
		_shop_editor.visible = enabled
	if _inventory_hint_label != null:
		_inventory_hint_label.visible = not enabled
	# The catalogue FILTERS column stays up in BOTH modes, deliberately.
	#
	# It was briefly hidden here to answer a "double filters" report, but that report was a symptom of
	# a different bug: the Load Card popup was being laid out into the editor's column instead of
	# covering the screen, so its filter column appeared BESIDE this one. The popup now mounts on a
	# CanvasLayer and dims the whole viewport, so only one filter column is ever readable at a time —
	# this one while the Shop is browsing, the popup's own while its modal is up, with this one behind
	# the dim. Hiding it also removed a whole column from _main_content, which re-split the HBox and
	# moved the card detail panel between modes; the layout must not shift when the mode does.
	if _shop_gear != null:
		_shop_gear.editor_mode = enabled

	_apply_shop_action_buttons()

	if enabled:
		# Open ON the card the player was already looking at — the gear reads as "edit THIS card", so
		# landing on a blank form (or on whatever was loaded last session) loses their place. Seeded
		# before the mirror below, so the mirror renders the newly loaded card rather than the old one.
		# Null (nothing selected yet) is a no-op in the editor, which keeps today's blank-form start.
		if _shop_editor != null and _selected_card_def != null:
			_shop_editor.request_edit_card(_selected_card_def)
		# Mirror whatever the editor is already holding, so the detail view is never blank on entry.
		if _shop_editor != null:
			_on_shop_editor_card_changed(_shop_editor.get_preview_definition())
			# Hand the detail view to the editor as its LIVE EDIT SURFACE: clicking a card region now
			# swaps the dynamic panel and highlights that region, and the base stats are inline-editable
			# on the card face — the behaviour the centre preview provides when the editor runs
			# standalone. Bound after the mirror so the deferred highlight measures a populated card.
			if _shop_preview != null:
				_shop_editor.bind_host_preview(_shop_preview)
	else:
		# Release it BEFORE the shop repaints, so the view goes back to being an ordinary read-only
		# card: no region clicks, no inline editing, no golden border left behind.
		if _shop_editor != null:
			_shop_editor.unbind_host_preview()
		# Back to the Shop's own reading of the selected card (price, owned count, button gating).
		_refresh_shop_info()

	# The chip is the one control guaranteed to exist in both modes, so focus lands there rather than
	# on a control that just left the tree.
	if _shop_gear != null and _shop_gear.visible:
		_shop_gear.grab_focus.call_deferred()


## Repoints the two action buttons at the active mode. In editor mode they are always pressable —
## loading and saving do not depend on affordability — so both are force-enabled.
func _apply_shop_action_buttons() -> void:
	if _buy_button == null or _sell_button == null:
		return
	if _shop_editor_mode:
		_buy_title_label.text = "LOAD CARD"
		_sell_title_label.text = "SAVE TO MOD"
		_buy_button.set_meta("base_color", SHOP_LOAD_COLOR)
		_sell_button.set_meta("base_color", MenuStyle.MOD_ORANGE)
		_buy_button.set_meta("on_press", _on_shop_editor_load_pressed)
		_sell_button.set_meta("on_press", _on_shop_editor_save_pressed)
		# The doubloon cost lines mean nothing here; the coin beside them is hidden with the row.
		_set_shop_cost_row_visible(_buy_cost_label, false)
		_set_shop_cost_row_visible(_sell_cost_label, false)
		_apply_shop_title_size(SHOP_ACTION_EDITOR_FONT_SIZE)
		_set_shop_button_enabled(_buy_button, true)
		_set_shop_button_enabled(_sell_button, true)
	else:
		_buy_title_label.text = "BUY"
		_sell_title_label.text = "SELL"
		_buy_button.set_meta("base_color", Color("#2E8B2E"))
		_sell_button.set_meta("base_color", Color("#A02323"))
		_buy_button.set_meta("on_press", _on_buy_pressed)
		_sell_button.set_meta("on_press", _on_sell_pressed)
		_set_shop_cost_row_visible(_buy_cost_label, true)
		_set_shop_cost_row_visible(_sell_cost_label, true)
		_apply_shop_title_size(SHOP_ACTION_FONT_SIZE)
	_paint_shop_button(_buy_button, false)
	_paint_shop_button(_sell_button, false)


## Re-styles both action-button titles at `size`. UITextStandard.attach reuses the control's existing
## UITextResponder when there is one, so calling it again on a mode switch updates the role opts in
## place rather than stacking a second responder.
func _apply_shop_title_size(size: int) -> void:
	for label: Label in [_buy_title_label, _sell_title_label]:
		if label == null:
			continue
		UITextStandard.attach(label, UITextStandard.Role.TITLE,
			{"base_size": size, "color": Color.WHITE})


## Hides/shows a cost label together with the coin beside it (they share a row).
func _set_shop_cost_row_visible(cost_label: Label, shown: bool) -> void:
	if cost_label == null:
		return
	var row: Control = cost_label.get_parent() as Control
	if row != null:
		row.visible = shown


func _on_shop_editor_load_pressed() -> void:
	if _shop_editor != null:
		_shop_editor.request_load_card()


func _on_shop_editor_save_pressed() -> void:
	if _shop_editor != null:
		_shop_editor.request_save_to_mod()


## Renders the card the editor is editing into the Shop's own detail view — the panel_only editor has
## no preview of its own. Mirrors _refresh_shop_info's rendering path so both modes paint the card the
## same way.
func _on_shop_editor_card_changed(definition: CardDefinition) -> void:
	if not _shop_editor_mode or _shop_preview == null or definition == null:
		return
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(definition, true)
	_shop_preview.update_card(inst)
	_shop_preview.apply_guild_style(definition.faction)
	_shop_preview.visible = true
	if _shop_owned_label != null:
		_shop_owned_label.text = "Editing: %s" % definition.card_name
	if _skin_row != null:
		_skin_row.visible = false

## Lifts the inventory browser's filter bar into the right-hand 20% filter column, switching it
## to a vertical stack (the column is narrow) inside that column's scroll container.
func _relocate_filter_bar() -> void:
	var bar: Control = _inventory_browser.get_filter_bar_container()
	if bar == null:
		return
	var old_parent: Node = bar.get_parent()
	if old_parent != null:
		old_parent.remove_child(bar)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inventory_browser.set_filter_bar_vertical(true)
	var scroll: ScrollContainer = _filter_col.find_child("FilterScroll", true, false)
	if scroll != null:
		scroll.add_child(bar)

## The Deck Stats tab's content: a full-width DeckStatsPanel, hidden until that tab is active.
## Its "Current Deck" source reads whichever editing tab the view was opened from, so the panel
## stays a live view of the deck being built.
func _setup_stats_section(parent: VBoxContainer) -> void:
	_stats_panel = DeckStatsPanel.new()
	_stats_panel.deck_dirs = shipped_deck_dirs()
	_stats_panel.working_deck_provider = _stats_working_deck_ids
	_stats_panel.visible = false
	_stats_panel.back_requested.connect(func() -> void: _set_active_tab(_stats_return_tab))
	parent.add_child(_stats_panel)

## The stats panel's live "Current Deck" ids: the working deck of the tab Deck Stats was opened
## from (the Deck Builder's player deck, or the Deck Editor's shipped deck being edited).
func _stats_working_deck_ids() -> Array:
	return _editor_deck_card_ids if _stats_return_tab == Tab.DECK_EDITOR else _deck_card_ids

## Opens the Deck Stats tab from either editing tab's "Deck Stats" button.
func _on_deck_stats_pressed() -> void:
	if _stats_panel == null:
		_setup_stats_section(_shell.root_column)
	if _active_tab == Tab.DECK_BUILDER or _active_tab == Tab.DECK_EDITOR:
		_stats_return_tab = _active_tab
	_stats_panel.working_deck_label = "Current Deck (Deck Editor)" \
		if _stats_return_tab == Tab.DECK_EDITOR else "Current Deck (Builder)"
	_set_active_tab(Tab.DECK_STATS)

## Keeps the Deck Stats panel live while it is showing: any change to the working deck it charts
## re-runs the analysis (its "Current Deck" source re-reads the ids through the provider).
func _refresh_stats_panel_if_live() -> void:
	if _stats_panel != null and _stats_panel.visible:
		_stats_panel.refresh()

## The shared EditorNavBar (DECK EDITOR / CARD EDITOR, both dev-gated), built here and handed to
## the top bar's left slot by _build_ui. It used to be a 60 px bottom strip; leaving is the top
## bar's red ✕ now, so nothing is left to justify a bar of its own.
func _build_nav_bar() -> void:
	_nav_bar = EditorNavBar.new()
	_nav_bar.set_current_view(_tab_to_view(start_tab))
	_nav_bar.nav_requested.connect(_on_nav_requested)
	# Roster mode (mini-game host) hides the developer Deck/Card editor nav options entirely,
	# leaving the cluster empty and therefore zero-width in the bar.
	if roster_mode:
		_nav_bar.set_editor_views_allowed(false)

## Routes an EditorNavBar request: SHOP / DECK BUILDER / DECK EDITOR switch the tab in place (no
## reload — they share this scene's catalogue); CARD EDITOR is bubbled up to the host ProfileBar
## to load its own scene.
func _on_nav_requested(view: int) -> void:
	match view:
		EditorNavBar.View.SHOP:
			_set_active_tab(Tab.SHOP)
		EditorNavBar.View.DECK_BUILDER:
			_set_active_tab(Tab.DECK_BUILDER)
		EditorNavBar.View.DECK_EDITOR:
			_set_active_tab(Tab.DECK_EDITOR)
		EditorNavBar.View.CARD_EDITOR:
			if DevTools.is_card_editor_enabled():
				_set_active_tab(Tab.SHOP)
				_set_shop_editor_mode(true)
		_:
			nav_requested.emit(view)

## The top bar's DECK button while this screen is open (wired as ProfileBar.deck_button_action):
## switch to the Deck Builder tab in place. The bottom nav bar is moved with it so the two bars
## never disagree about which view is showing. A no-op when that tab is already active.
func _on_profile_bar_deck_pressed() -> void:
	if _active_tab == Tab.DECK_BUILDER:
		return
	_set_active_tab(Tab.DECK_BUILDER)
	if _nav_bar != null:
		_nav_bar.set_current_view(EditorNavBar.View.DECK_BUILDER)

## The top bar's SHOP button while this screen is open, the mirror of _on_profile_bar_deck_pressed:
## switch to the Shop tab in place. Together the two make the top bar the only navigation this
## screen needs, which is why the bottom bar no longer carries SHOP / DECK BUILDER.
func _on_profile_bar_shop_pressed() -> void:
	if _active_tab == Tab.SHOP:
		return
	_set_active_tab(Tab.SHOP)
	if _nav_bar != null:
		_nav_bar.set_current_view(EditorNavBar.View.SHOP)

## Maps a Tab to the EditorNavBar view it highlights. Deck Stats is a sub-view of the editing tab
## it was opened from, so it keeps that tab's highlight.
func _tab_to_view(tab: int) -> int:
	match tab:
		Tab.SHOP:
			return EditorNavBar.View.SHOP
		Tab.DECK_EDITOR:
			return EditorNavBar.View.DECK_EDITOR
		Tab.DECK_STATS:
			return EditorNavBar.View.DECK_EDITOR if _stats_return_tab == Tab.DECK_EDITOR \
				else EditorNavBar.View.DECK_BUILDER
		_:
			return EditorNavBar.View.DECK_BUILDER

## Switches the active tab: swaps the right panel (Deck Builder deck grid / Buy-Sell / Deck Editor
## deck grid), shows/hides the matching controls row, repartitions the three columns (20/40/40 for
## the two editing tabs, 20/50/30 for the shop), and re-scopes the shared catalogue grid — owned
## cards (Deck Builder) or the full catalogue (Shop / Deck Editor, the latter across all seasons).
func _set_active_tab(tab: Tab) -> void:
	if tab == Tab.SHOP and _shop_section == null:
		_setup_shop_section(_right_col)
	if tab == Tab.DECK_BUILDER and _deck_section == null:
		_setup_deck_section(_right_col)
	elif tab == Tab.DECK_EDITOR and not roster_mode and _editor_section == null:
		_setup_editor_section(_right_col)
	elif tab == Tab.DECK_STATS and not roster_mode and _stats_panel == null:
		_setup_stats_section(_shell.root_column)
	if _inventory_browser != null:
		_inventory_browser.begin_update()
	if _right_wrap != null:
		_right_wrap.set_expanded(false)
		_right_wrap.set_expansion_enabled(tab in [Tab.DECK_BUILDER, Tab.DECK_EDITOR])
	_active_tab = tab
	var is_builder: bool = tab == Tab.DECK_BUILDER
	var is_shop: bool = tab == Tab.SHOP
	var is_editor: bool = tab == Tab.DECK_EDITOR
	var is_stats: bool = tab == Tab.DECK_STATS
	# Returning to a deck tab restores its selection as the deck used for play.
	if is_builder and not roster_mode and _saved_decks_dropdown != null:
		var selected: int = _saved_decks_dropdown.selected - 1
		if selected >= 0 and selected < _saved_deck_names.size() and _saved_deck_kinds[selected] == ENTRY_LOAD:
			_activate_saved_deck(_saved_deck_names[selected], _xl_mode)
	elif is_editor and not _editor_deck_path.is_empty():
		var selected: DeckDefinition = load(_editor_deck_path) as DeckDefinition
		if selected != null:
			_activate_editor_deck(selected)
	# The right-click detail preview is a deck-editing affordance — dismiss it on every switch.
	_hide_detail_preview()
	# Deck Stats replaces the whole three-column layout with the full-width analytics panel.
	if _main_content != null:
		_main_content.visible = not is_stats
	if _stats_panel != null:
		_stats_panel.visible = is_stats
		if is_stats:
			# Re-list sources (saved decks / shipped files may have changed) and recompute.
			_stats_panel.refresh_sources()
	# The pillar strips live inside the two deck panels, so they follow those panels' visibility.
	# Swap the right-hand panel: the Deck Builder's deck grid, the Buy/Sell panel, or the Deck
	# Editor's deck grid.
	if _deck_section != null:
		_deck_section.visible = is_builder
	if _shop_section != null:
		_shop_section.visible = is_shop
		if _shop_scroll != null: _shop_scroll.visible = is_shop
	# CARD EDITOR mode belongs to the Shop tab alone: the editor sits in the shared left column, so
	# leaving the tab without dropping the mode would leave it covering another tab's card grid.
	if not is_shop and _shop_editor_mode:
		_set_shop_editor_mode(false)
	if _editor_section != null:
		_editor_section.visible = is_editor
	# Swap the deck-management controls row to match the active editing tab (none on the Shop tab).
	if _deck_controls_row != null:
		_deck_controls_row.visible = is_builder
	if _editor_controls_row != null:
		_editor_controls_row.visible = is_editor
	# The CONTROLS page can be empty on this tab (SHOP with dev tools off) — hide its tab if so.
	_refresh_controls_tab_visibility()
	# Deck Builder / Deck Editor: 20/40/40. Shop: 20/50/30 (a wider catalogue beside Buy/Sell).
	# The edge columns' ratios live on their collapse wrappers (see CollapsiblePanel.wrap).
	_shell.set_mode(is_shop)

	# Keep the nav bar's active-view highlight in sync with the current tab.
	if _nav_bar != null:
		_nav_bar.set_current_view(_tab_to_view(tab))
	# Catalogue scope: Deck Builder shows only owned cards; Shop and Deck Editor show the full
	# catalogue. The Deck Editor is a developer view, so it also drops the season filter to reveal
	# every season at once. All three size cards to fit 4 across their panel.
	if _inventory_browser != null:
		if roster_mode and roster_deck_library != null and roster_deck_library.has_method("is_season_unlocked"):
			_inventory_browser.set_season_visibility(roster_deck_library.is_season_unlocked)
		_inventory_browser.set_owned_only(is_builder)
		# The catalogue may shed columns at the supported narrow floor while retaining authored card
		# proportions. Deck/editor panes below remain exact 4/8-column editing surfaces.
		if _uses_responsive_catalogue():
			_inventory_browser.set_responsive_target_columns(4, 150.0)
		else:
			_inventory_browser.set_target_columns(4)
		# Shop: list everything in a season the player has reached, and let the browser grey the
		# cards they cannot buy yet (LOCKED) rather than hiding them outright — that is what makes an
		# Exotic Icon's unlock discoverable. The browser's UNLOCKED toggle, on by default, still
		# keeps them out of the way until asked for. Roster Deck Builder: hide non-Icons so only
		# roster-eligible cards show. Both cleared on the other tabs.
		var predicate: Callable = Callable()
		var locked_predicate: Callable = Callable()
		if is_shop:
			predicate = Callable(self, "_is_card_visible_in_shop")
			locked_predicate = Callable(self, "_is_card_locked_in_shop")
		elif is_builder and roster_mode:
			predicate = Callable(self, "_is_roster_card")
		_inventory_browser.set_visibility_predicate(predicate)
		_inventory_browser.set_locked_predicate(locked_predicate)
		# The Deck Editor is a DevTools-gated authoring view over the shipped content, so it alone
		# reveals seasons the profile hasn't unlocked; Shop and Deck Builder keep them invisible.
		_inventory_browser.set_show_locked_seasons(is_editor)
		if is_editor:
			_inventory_browser.set_season_filter(-1)
		# SYNC only means something on the two pages with a deck panel beside the catalogue. The
		# Shop's right-hand panel is Buy/Sell controls, so there is nothing there to filter.
		_inventory_browser.set_filter_sync_available(is_builder or is_editor)
		# Re-point the mirror at THIS tab's deck panel, and clear the one it just left so a filtered
		# grid is never abandoned mid-filter on a tab the toggle is no longer visible on.
		_clear_filter_sync_targets()
		_push_filter_sync()
	# Retitle the left panel for its current role, with a matching click / double-click hint.
	if _inventory_title_label != null:
		var builder_title := "Unlocked Fighters" if roster_favorites else ("Your Roster Cards" if roster_mode else "Inventory")
		_inventory_title_label.text = builder_title if is_builder else ("Shop" if is_shop else "Inventory")
		_inventory_title_label.get_parent().visible = _active_tab != Tab.DECK_EDITOR
	if _inventory_hint_label != null:
		_inventory_hint_label.text = "Click a card to buy or sell it." if is_shop \
			else ("Select a fighter to add or remove." if roster_favorites else "(Double-click a card to Add/Remove)")
	# Selection cursor: the catalogue grid is the active (glowing, arrow-driven) grid by default on
	# every tab. On the editing tabs, TAB swaps it to that tab's deck grid. Activating a grid
	# auto-selects its first card so the highlight — and the Shop preview — is never blank.
	_active_grid_is_deck = false
	if _inventory_browser != null:
		_inventory_browser.set_selection_active(true)
	if _deck_grid_browser != null:
		_deck_grid_browser.set_selection_active(false)
	if _editor_grid_browser != null:
		_editor_grid_browser.set_selection_active(false)
	if is_shop:
		# Pull the catalogue's current selection straight into the Buy/Sell readout (a live
		# selection arrives later via card_selected once the catalogue finishes loading).
		if _inventory_browser != null:
			_selected_card_def = _inventory_browser.get_selected_card_def()
		_refresh_shop_info()

	if _inventory_browser != null:
		_inventory_browser.end_update()

# ---------------------------------------------------------------------------
# Card selection / preview
# ---------------------------------------------------------------------------

## Single click selects a card — used by the Shop tab's Buy/Sell readout. Card details
## themselves appear in the browser's floating hover preview.
func _on_browser_card_selected(card_def: CardDefinition) -> void:
	_selected_card_def = card_def
	# On an editing tab, selecting a catalogue card (click or arrow) returns the selection cursor to
	# the catalogue grid when that tab's deck grid had it (mouse mirrors TAB). On the Shop tab the
	# selection feeds the Buy/Sell readout instead.
	if _active_tab != Tab.SHOP:
		if _active_grid_is_deck:
			_set_active_grid(false)
		_refresh_favorite_action()
		return
	_refresh_shop_info()

## Clicking a deck card (Deck Builder or Deck Editor tab) makes that tab's deck grid the active
## selection grid, so TAB and the arrow keys then drive it. No-op when it's already active.
func _on_deck_grid_card_selected(_card_def: CardDefinition) -> void:
	if _active_tab != Tab.SHOP and not _active_grid_is_deck:
		_set_active_grid(true)
	_refresh_favorite_action()


func _refresh_favorite_action() -> void:
	if not is_instance_valid(_favorite_button):
		return
	var browser := _active_selection_browser()
	var card := browser.get_selected_card_def() if browser != null else null
	_favorite_button.disabled = card == null
	_favorite_button.text = "Remove Favorite" if card != null and card.id in _deck_card_ids else "Add Favorite"


func _toggle_selected_favorite() -> void:
	var browser := _active_selection_browser()
	var card := browser.get_selected_card_def() if browser != null else null
	if card == null:
		return
	if card.id in _deck_card_ids:
		_on_deck_card_double_clicked(card)
	else:
		_add_to_roster(card)

## Right-clicking a card (on either editing tab) toggles a floating detail preview of it: the
## first right-click pops the preview up at the cursor; right-clicking the same card again — or
## switching tabs — dismisses it. Right-clicking a different card swaps the preview to that card.
func _on_card_right_clicked(card_def: CardDefinition) -> void:
	if _active_tab == Tab.SHOP or card_def == null:
		return
	if _detail_preview == null:
		_detail_preview = CardPreviewController.new()
		add_child(_detail_preview)
	if _detail_preview.is_preview_visible() and _preview_card_id == card_def.id:
		_hide_detail_preview()
		return
	# The outside-click handler already closed this same card's preview on this frame — that click
	# WAS the toggle-off, so leave it closed rather than immediately reopening it.
	if _preview_dismissed_card_id == card_def.id and _preview_dismissed_frame == Engine.get_process_frames():
		return
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	_detail_preview.show_card_floating(inst, get_global_mouse_position())
	_preview_card_id = card_def.id

## Dismisses the right-click detail preview and forgets which card it was showing.
func _hide_detail_preview() -> void:
	if _detail_preview != null:
		_detail_preview.hide_preview()
	_preview_card_id = &""

## Closes the floating detail preview when a click lands anywhere but on the panel itself. The
## card and frame are recorded so _on_card_right_clicked can tell "right-clicked the open card to
## close it" (which arrives on this same frame, since _input runs before the tile's gui_input)
## apart from "right-clicked a card while some other card's preview was open".
func _dismiss_preview_on_outside_click() -> void:
	if _detail_preview == null or not _detail_preview.is_preview_visible():
		return
	# get_global_mouse_position() is the same canvas space the panel is positioned and measured in
	# (see CardPreviewController._position_preview), which an InputEventMouseButton's own
	# global_position — a window/screen coordinate — is not.
	if _detail_preview.get_preview_rect().has_point(get_global_mouse_position()):
		return
	_preview_dismissed_card_id = _preview_card_id
	_preview_dismissed_frame = Engine.get_process_frames()
	_hide_detail_preview()

## Leaving the screen (freed, reparented, or merely hidden by a host) takes the floating preview
## with it — it is top_level, so it would otherwise keep drawing over whatever comes next.
func _exit_tree() -> void:
	_autosave_player_deck()
	_hide_detail_preview()
	# Header pickers and staged controls can remain unparented when construction is canceled.
	for picker: Control in [_saved_decks_dropdown, _deck_picker, _nav_bar, _deck_controls_row, _editor_controls_row]:
		if is_instance_valid(picker) and picker.get_parent() == null:
			picker.free()

# ---------------------------------------------------------------------------
# Deck editing (double-click to add / remove)
# ---------------------------------------------------------------------------

## Double-clicking a catalogue card adds a copy to the active editing tab's deck — the Deck
## Builder's (subject to the deck's caps) or the Deck Editor's (no caps). A no-op on the Shop tab,
## whose single grid is for buying/selling.
func _on_inventory_card_double_clicked(card_def: CardDefinition) -> void:
	match _active_tab:
		Tab.DECK_BUILDER:
			if roster_favorites and card_def.id in _deck_card_ids:
				_on_deck_card_double_clicked(card_def)
			else:
				_add_card_to_deck(card_def)
		Tab.DECK_EDITOR:
			_add_card_to_editor_deck(card_def)

## Double-clicking a deck card removes one copy of it.
func _on_deck_card_double_clicked(card_def: CardDefinition) -> void:
	if not _player_deck_session.remove_one(card_def.id):
		return
	_refresh_deck_grid()

func _add_card_to_deck(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if roster_mode:
		_add_to_roster(card_def)
		return
	# The DECK-LIMIT caps below (size, copies, class composition) are hard in Standard mode and
	# ADVISORY in XL mode. An XL deck is built by fusing whole decks together, so it has to be
	# allowed to overfill and then be trimmed back — the Save button is where legality is enforced
	# (see _deck_save_blockers), and every over-limit add says so as it happens. Ownership is NOT
	# part of that relaxation: it is an economy rule, not a deck-building limit, so it stays hard
	# in both modes.
	var over_limit: String = ""
	if _deck_card_ids.size() >= _deck_size_limit():
		over_limit = "Deck is full — %d cards is the limit." % _deck_size_limit()
	var max_copies: int = _max_copies_of(card_def)
	var current: int = _count_in_deck(card_def.id)
	if over_limit.is_empty() and current >= max_copies:
		var rarity_name: String = Constants.Rarity.keys()[card_def.rarity].capitalize()
		var copy_word: String = "copy" if max_copies == 1 else "copies"
		over_limit = "%s cards are limited to %d %s — '%s' is at the limit." % [
			rarity_name, max_copies, copy_word, card_def.card_name]
	# Class composition caps: at most MAX_ICONS Icons, MAX_MINIONS Minions (doubled in XL).
	if over_limit.is_empty() and card_def.card_class == Constants.CardClass.ICON \
			and _count_class_in_deck(Constants.CardClass.ICON) >= _max_icons_limit():
		over_limit = "A deck can hold at most %d Icons." % _max_icons_limit()
	if over_limit.is_empty() and card_def.card_class == Constants.CardClass.MINION \
			and _count_class_in_deck(Constants.CardClass.MINION) >= _max_minions_limit():
		over_limit = "A deck can hold at most %d Minions." % _max_minions_limit()
	if not over_limit.is_empty() and not _xl_mode:
		_show_status(over_limit, false)
		return
	# Ownership cap: you can only stack as many copies as you actually own.
	var owned: int = CardCollectionMgr.get_owned_count(card_def.id)
	if current >= owned:
		if owned == 0:
			_show_status("You don't own '%s' — buy it from the Shop first." % card_def.card_name, false)
		else:
			var owned_word: String = "copy" if owned == 1 else "copies"
			_show_status("You only own %d %s of '%s'." % [owned, owned_word, card_def.card_name], false)
		return
	_player_deck_session.add_card(card_def.id)
	_refresh_deck_grid()
	if not over_limit.is_empty():
		_show_status("%s Added anyway — trim before saving." % over_limit, false)

## The same class, season, ownership and uniqueness policy guards catalogue, add and save.
func _add_to_roster(card_def: CardDefinition) -> void:
	var error: String = _roster_rules().add_error(_deck_card_ids, card_def)
	if not error.is_empty():
		_show_status(error, false)
		return
	_player_deck_session.add_card(card_def.id)
	_refresh_deck_grid()
	var area := "favorites" if roster_favorites else "roster"
	_show_status("Added '%s' to your %s." % [card_def.card_name, area], true)

func _on_clear_pressed() -> void:
	if not _player_deck_session.clear():
		return
	_refresh_deck_grid()
	var area := "the deck"
	if roster_mode:
		area = "your favorites" if roster_favorites else "your roster"
	_show_status("Cleared %s." % area, true)

## Returns how many copies of card_id are already in the working deck.
func _count_in_deck(card_id: StringName) -> int:
	var n: int = 0
	for cid: StringName in _deck_card_ids:
		if cid == card_id:
			n += 1
	return n

## Returns how many cards of the given class are in the Deck Builder's working deck.
func _count_class_in_deck(card_class: Constants.CardClass) -> int:
	return _count_class_in(_deck_card_ids, card_class)

## Returns how many cards of the given class are in an arbitrary card-id list.
func _count_class_in(ids: Array[StringName], card_class: Constants.CardClass) -> int:
	var n: int = 0
	for cid: StringName in ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null and card.card_class == card_class:
			n += 1
	return n

## The copy cap for ONE card under the active format: the rarity table (Minions get the looser
## MAX_COPIES_MINION — the twenty minion slots are the deck's chassis, not its toolbox), with the
## Common/Odd caps doubled in XL. Icons are one copy each whatever their rarity, which is a separate
## rule in DeckDefinition.validate and is spelled out here so the builder cannot disagree with it.
##
## Single definition, shared by the add path and the violation scan, so a card can never be
## accepted by one and flagged by the other.
func _max_copies_of(card_def: CardDefinition) -> int:
	if card_def.card_class == Constants.CardClass.ICON:
		return 1
	var caps: Dictionary = Constants.MAX_COPIES_MINION \
		if card_def.card_class == Constants.CardClass.MINION else Constants.MAX_COPIES
	var max_copies: int = int(caps.get(card_def.rarity, 1))
	if _xl_mode and (card_def.rarity == Constants.Rarity.COMMON or card_def.rarity == Constants.Rarity.ODD):
		max_copies *= 2
	return max_copies

## The Current Deck grid's red-border test. See _recompute_deck_violations.
func _is_deck_card_violating(card_def: CardDefinition) -> bool:
	return card_def != null and _deck_violations.has(card_def.id)

## Recomputes which card ids in the working deck break a deck-building rule, so the Current Deck
## grid can paint them red.
##
## ATTRIBUTION IS THE POINT. _deck_save_blockers already says what is wrong in words, but a
## deck-wide sentence ("a deck can hold at most 6 Icons") is only actionable once the player can see
## WHICH cards to pull. So a class or guild overflow flags every member of the offending group —
## any one of them is a legitimate card to cut — rather than flagging nothing.
##
## Mirrors the rules _deck_save_blockers enforces: copy caps by rarity, Icon uniqueness, the format's
## guild cap, the class caps, and ownership. Deck SIZE is deliberately absent — it is a property of
## the deck as a whole and belongs to no individual card, and the size count already reports it.
func _recompute_deck_violations() -> void:
	_deck_violations = {}
	if roster_mode:
		return

	var counts: Dictionary = {}
	for cid: StringName in _deck_card_ids:
		counts[cid] = int(counts.get(cid, 0)) + 1

	# Per-card rules: over its copy cap, or more copies stacked than the collection can cover.
	for cid: StringName in counts:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card == null:
			# An id the database cannot resolve is itself a save blocker — flag it so the tile that
			# somehow rendered for it is not the one card on screen with nothing wrong.
			_deck_violations[cid] = true
			continue
		var n: int = int(counts[cid])
		if n > _max_copies_of(card) or n > CardCollectionMgr.get_owned_count(cid):
			_deck_violations[cid] = true

	# Class caps.
	_flag_class_overflow(Constants.CardClass.ICON, _max_icons_limit())
	_flag_class_overflow(Constants.CardClass.MINION, _max_minions_limit())

	# Guild cap: Standard is mono-guild, XL allows all six. Rank the guilds by how many cards each
	# fields and flag everything outside the allowed top slice — the minority guilds are the ones
	# the player is being asked to cut, and flagging the majority instead would read as nonsense.
	var max_guilds: int = int(Constants.DECK_RULES.get(_deck_save_mode(), {}).get("max_guilds", 6))
	var by_guild: Dictionary = {}
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null:
			by_guild[card.faction] = int(by_guild.get(card.faction, 0)) + 1
	if by_guild.size() <= max_guilds:
		return
	var ranked: Array = by_guild.keys()
	ranked.sort_custom(_guild_by_count_desc.bind(by_guild))
	var over_quota: Dictionary = {}
	for i: int in range(max_guilds, ranked.size()):
		over_quota[ranked[i]] = true
	for cid: StringName in counts:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null and over_quota.has(card.faction):
			_deck_violations[cid] = true

## Guild ranking for the guild-cap scan: most cards first, ties broken by enum order so the same
## deck always flags the same guilds (an unstable tie would make the red borders flicker between
## two evenly-split guilds on every edit).
func _guild_by_count_desc(a: int, b: int, by_guild: Dictionary) -> bool:
	var ca: int = int(by_guild.get(a, 0))
	var cb: int = int(by_guild.get(b, 0))
	if ca != cb:
		return ca > cb
	return a < b

## Flags every card of `card_class` in the deck when that class is over `limit`.
func _flag_class_overflow(card_class: Constants.CardClass, limit: int) -> void:
	if _count_class_in_deck(card_class) <= limit:
		return
	for cid: StringName in _deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null and card.card_class == card_class:
			_deck_violations[cid] = true

## Rebuilds the deck grid from _deck_card_ids and refreshes the count readout.
func _refresh_deck_grid() -> void:
	if _deck_section == null:
		return
	# Before the grid rebinds: _bind_tile asks _is_deck_card_violating per tile, and that reads the
	# set computed here, so this has to be current by the time set_card_source lands.
	_recompute_deck_violations()
	if _deck_grid_browser != null:
		var defs: Array = []
		for cid: StringName in _deck_card_ids:
			var card: CardDefinition = CardDatabase.get_card(cid)
			if card != null:
				defs.append(card)
		_deck_grid_browser.set_card_source(defs)
		# set_card_source parks and rebinds every tile, which paints the borders — but a refresh that
		# changed only WHICH cards are illegal (an ownership change, an XL toggle) leaves the tiles
		# bound and untouched, so re-assert over the live window too. Cheap: window-bounded.
		_deck_grid_browser.refresh_violations()

	var count: int = _deck_card_ids.size()
	if roster_mode:
		if _roster_workflow != null:
			_roster_workflow.refresh_header()
		_deck_count_label.text = _roster_rules().summary(_deck_card_ids)
		var full: bool = count >= roster_limit
		_deck_count_label.add_theme_color_override(
			"font_color", Color("#66CC66") if full else Color(0.7, 0.7, 0.8))
	else:
		_refresh_deck_headers()
	_clear_button.disabled = _deck_card_ids.is_empty()
	_refresh_favorite_action()
	_update_save_gate()
	# Live metrics: this tab's pillar strip and (if showing) the Deck Stats panel track every edit.
	if _pillar_strip != null:
		_pillar_strip.update_from_ids(_deck_card_ids)
	if _stats_return_tab == Tab.DECK_BUILDER:
		_refresh_stats_panel_if_live()

# ---------------------------------------------------------------------------
# Save / load
# ---------------------------------------------------------------------------

## Every reason the working deck cannot be saved, most structural first, or an empty array when it
## is legal. This is the single definition of "saveable" — the Save button's enabled state, its
## tooltip and the press-time backstop all read it, so they can never disagree.
##
## Deck limits (size, copies, guild count) come from DeckDefinition.validate() so the builder and
## the engine judge a deck by exactly the same rules. Ownership is checked here too because XL's
## bulk deck-fusing can stack more copies than the player owns, which single-card adds cannot.
func _deck_save_mode() -> Constants.DeckMode:
	return Constants.DeckMode.XL if _xl_mode else Constants.DeckMode.STANDARD

func _deck_save_blockers() -> Array[String]:
	return _player_deck_session.blockers(
		_deck_name_edit.text if _deck_name_edit != null else "",
		CardDatabase, CardCollectionMgr.get_owned_count)

## Enables or disables the Save button from _deck_save_blockers, putting every unmet condition in
## its tooltip so a disabled button always explains itself.
func _update_save_gate() -> void:
	if roster_mode or _save_button == null:
		return
	var blockers: Array[String] = _deck_save_blockers()
	# Deliberately NOT Button.disabled. A disabled Button swallows the click without emitting
	# `pressed`, so the single moment the player most wants an explanation — pressing the greyed-out
	# Save — was the one moment nothing whatsoever happened. The button stays live and greys itself
	# by modulate instead; _on_save_pressed already refuses an illegal deck, and now flashes the
	# reason on the status line when it does.
	_save_button.modulate = Color.WHITE if blockers.is_empty() else SAVE_BLOCKED_MODULATE
	if blockers.is_empty():
		_save_button.tooltip_text = "Save this deck."
	else:
		_save_button.tooltip_text = "Cannot save yet:\n• %s" % "\n• ".join(blockers)

## Flips the builder between Standard and XL deck formats. Non-destructive: the working card
## list is preserved (an over-limit list simply cannot save until trimmed), while the saved-deck
## dropdown, the count label and every limit re-read the new mode.
func _on_xl_toggle_pressed() -> void:
	_set_xl_mode(not _xl_mode)
	_show_status("XL format: limits doubled (80 cards)." if _xl_mode
		else "Standard format: 40-card decks.", true)

## Applies a deck-format change: updates the toggle's label, re-lists the mode's saved decks and
## refreshes the deck grid so the count label and full-deck colour re-read the new limits.
func _set_xl_mode(enabled: bool) -> void:
	if _xl_mode == enabled:
		return
	_player_deck_session.set_format(enabled)
	if _xl_toggle_button != null:
		_xl_toggle_button.text = "FORMAT: XL" if _xl_mode else "FORMAT: STANDARD"
	_refresh_saved_decks_dropdown()
	if not roster_mode:
		_refresh_deck_grid()

## Typing in the deck-name field changes whether the deck can be saved, so the gate re-reads.
func _on_deck_name_changed(_text: String) -> void:
	_player_deck_session.set_deck_name(_text)
	_update_save_gate()

func _on_player_deck_profile_switched(profile_id: String, _username: String) -> void:
	# profile_deleted also fires when a non-active profile is removed; that must not discard the
	# still-active owner's work.
	if _player_deck_session.profile_id == profile_id:
		return
	_player_deck_session.invalidate()
	_player_deck_session = PlayerDeckEditingSession.new()
	_player_deck_session.bind_profile(profile_id)
	if _deck_header != null:
		_deck_header.close_tray()
	if _editor_header != null:
		_editor_header.close_tray()
	if _saved_decks_dropdown != null:
		_saved_decks_dropdown.close_picker()
	if _deck_name_edit != null:
		_deck_name_edit.text = ""
	if _xl_toggle_button != null:
		_xl_toggle_button.text = "Format: Standard"
	_hide_detail_preview()
	_refresh_saved_decks_dropdown()
	_refresh_deck_grid()
	if _status_label != null:
		_show_status("Profile changed. Start or load this profile's deck before saving.", false)

func _on_save_pressed() -> void:
	# Validate again at save: collection ownership can change while the editor is open.
	if roster_mode:
		if _roster_profile_id != ProfileMgr.get_profile_id():
			_reload_roster_profile()
			_show_status("Profile changed. Review this profile's roster before saving.", false)
			return
		var normalized: Dictionary = _roster_rules().normalize(_deck_card_ids)
		if not (normalized.errors as Array).is_empty():
			_show_status(str(normalized.errors[0]), false)
			return
		if _roster_workflow != null:
			_roster_workflow.save_current()
			return
		var area := "favorites" if roster_favorites else "roster"
		if not roster_set.is_valid():
			_show_status("No %s storage is available." % area, false)
			return
		var saved: Variant = roster_set.call(_deck_card_ids.duplicate())
		if saved is bool and not saved:
			_show_status("Could not save your %s." % area, false)
			return
		_show_status("Saved your %s (%s)." % [area, _roster_rules().summary(_deck_card_ids)], true)
		return
	# The Save button greys itself but stays pressable (see _update_save_gate), so this is the
	# primary path for a blocked save, not a backstop: it is where the player finds out WHY. The
	# first blocker is the most structural one; the rest stay in the button's tooltip so a single
	# line of status text cannot push the card grid around.
	var blockers: Array[String] = _deck_save_blockers()
	if not blockers.is_empty():
		var hint: String = blockers[0]
		if blockers.size() > 1:
			hint += "  (+%d more — hover Save for the full list)" % (blockers.size() - 1)
		_flash_status(hint, false)
		return
	var deck_name: String = _deck_name_edit.text.strip_edges()
	var portrait_source: DeckDefinition = _portrait_source(false)
	var deck: DeckDefinition = _player_deck_session.save(deck_name,
		portrait_source.profile_card_id if portrait_source != null else &"", DeckMgr,
		ProfileMgr.get_profile_id())
	if deck == null:
		var message: String = "Could not save the deck. Your draft is still unsaved."
		if _player_deck_session.last_save_error == ERR_BUSY:
			message = "Profile changed. Review this profile's deck before saving."
		_show_status(message, false)
		return
	# DeckMgr.save_deck replaces by name, so re-saving the loaded deck overwrites it in place; typing
	# a different name in the field is the "save as a copy" path. Either way the dropdown ends up
	# pointing at what was just written, so a further edit + Save keeps overwriting the same deck.
	_refresh_saved_decks_dropdown()
	_select_deck_in_dropdown(StringName(deck_name))
	var draft_path := ProfileMgr.get_profile_path(PLAYER_DRAFT_FILE)
	if FileAccess.file_exists(draft_path): preload("res://shared/util/profile_json.gd").write(draft_path, {"version": 1, "pending": false})
	_activate_saved_deck(StringName(deck_name), _xl_mode)
	_refresh_deck_headers()
	_show_status("Saved deck '%s' (%d cards)." % [deck_name, deck.card_ids.size()], true)

## Selecting a dropdown entry either LOADS that saved deck into the editor or, for XL mode's
## standard-deck section, ADDS its cards to the working deck (index 0 is the placeholder).
func _on_saved_deck_chosen(index: int) -> void:
	if index <= 0 or index > _saved_deck_names.size():
		return
	var deck_name: StringName = _saved_deck_names[index - 1]
	var kind: String = _saved_deck_kinds[index - 1]
	if kind == ENTRY_HEADING:
		return
	if kind == ENTRY_ADD:
		_append_standard_deck(deck_name)
		# Back to the placeholder so the SAME entry can be picked again — an OptionButton only
		# emits item_selected when the selection changes, and adding one deck twice (a PILLARMAX)
		# is the headline use of this section.
		_saved_decks_dropdown.select(0)
		return
	var deck: DeckDefinition = _saved_decks_dropdown.get_item_metadata(index, &"deck") as DeckDefinition
	if deck == null:
		_show_status("Could not load '%s'." % deck_name, false)
		return
	_apply_loaded_deck(deck)
	_refresh_deck_grid()
	_show_status("Loaded deck '%s'." % deck.deck_name, true)

## Appends every card of a saved STANDARD deck to the working XL deck. Deliberately unclamped:
## the working list may overfill past the 80-card limit (and past copy caps) so two decks can be
## dropped in and then trimmed, which is exactly the workflow the Save gate exists to police.
func _append_standard_deck(deck_name: StringName) -> void:
	var deck: DeckDefinition = DeckMgr.get_deck(deck_name)
	if deck == null:
		_show_status("Could not load '%s'." % deck_name, false)
		return
	if deck.card_ids.is_empty():
		_show_status("'%s' has no cards to add." % deck_name, false)
		return
	_player_deck_session.append_ids(deck.card_ids)
	_refresh_deck_grid()
	var count: int = _deck_card_ids.size()
	var limit: int = _deck_size_limit()
	if count > limit:
		_show_status("Added '%s' (+%d) — deck is %d/%d, %d over. Trim it to save." % [
			deck_name, deck.card_ids.size(), count, limit, count - limit], false)
	else:
		_show_status("Added '%s' (+%d) — deck is %d/%d." % [
			deck_name, deck.card_ids.size(), count, limit], true)

## Loads a saved deck into the Deck Builder's working state: its cards, its NAME into the name field,
## and its entry selected in the saved-decks dropdown. Carrying the name across is what lets an edit
## be committed with a bare Save press — the field is already the deck you loaded, and DeckMgr
## replaces by name. Callers refresh the deck grid themselves (the opening build already does).
func _apply_loaded_deck(deck: DeckDefinition) -> void:
	# A deck bigger than the standard size is an XL deck wherever it came from (the Deck Editor's
	# XL folders, an XL save) — adopt XL mode so its limits and save routing match the content.
	if deck.card_ids.size() > DECK_SIZE:
		_set_xl_mode(true)
	_player_deck_session.load_deck(deck)
	if _deck_name_edit != null:
		_deck_name_edit.text = deck.deck_name
	_select_deck_in_dropdown(StringName(deck.deck_name))
	_activate_saved_deck(StringName(deck.deck_name), _xl_mode)

## Points the saved-decks dropdown at `deck_name`, falling back to index 0 (the "Load saved deck…"
## placeholder) when it has no entry. OptionButton.select() does not emit item_selected, so this
## never re-enters _on_saved_deck_chosen.
func _select_deck_in_dropdown(deck_name: StringName) -> void:
	if _saved_decks_dropdown == null:
		return
	# Only a LOAD entry can be "the deck you are editing" — XL mode also lists the standard decks
	# as add-actions, and a standard deck may share a name with an XL one.
	var index: int = -1
	for i: int in range(_saved_deck_names.size()):
		var candidate: DeckDefinition = _saved_decks_dropdown.get_item_metadata(i + 1, &"deck") as DeckDefinition
		if _saved_deck_kinds[i] == ENTRY_LOAD and _saved_deck_names[i] == deck_name \
				and candidate != null and (candidate.card_ids.size() > DECK_SIZE) == _xl_mode:
			index = i
			break
	_saved_decks_dropdown.select((index + 1) if index >= 0 else 0)

func _refresh_saved_decks_dropdown() -> void:
	if _saved_decks_dropdown == null:
		return  # roster mode has no saved-decks dropdown
	_saved_decks_dropdown.clear()
	_saved_deck_names.clear()
	_saved_deck_kinds.clear()
	_saved_decks_dropdown.add_item("Load saved XL deck…" if _xl_mode else "Load saved deck…")
	var saved: Array[DeckDefinition] = SavedDeckPickerPopup.available_decks(_xl_mode)
	if not _xl_mode:
		saved.append_array(SavedDeckPickerPopup.available_decks(true))
	for deck: DeckDefinition in saved:
		var label: String = deck.deck_name
		var is_active: bool = DeckMgr.is_active_xl_deck(StringName(deck.deck_name)) if deck.card_ids.size() > DECK_SIZE \
				else DeckMgr.is_active_deck(StringName(deck.deck_name))
		if is_active:
			label += "   ★ Active"
		_add_dropdown_entry(label, StringName(deck.deck_name), ENTRY_LOAD, deck)
	if not _xl_mode:
		return
	# XL mode's second section: the standard decks, offered as ADDITIONS rather than loads. An XL
	# deck is two standard decks' worth of cards, so building one by fusing decks you already have
	# is the shortest path to every XL style — the same deck twice is a PILLARMAX, two different
	# guilds' decks is a DUO. Adding never replaces the working deck and never clamps to the size
	# limit; the Save button is what holds the line (see _deck_save_blockers).
	var standard: Array[DeckDefinition] = SavedDeckPickerPopup.available_decks()
	if standard.is_empty():
		return
	_add_dropdown_entry("── Add a standard deck's cards ──", &"", ENTRY_HEADING)
	_saved_decks_dropdown.set_item_disabled(_saved_decks_dropdown.item_count - 1, true)
	for deck: DeckDefinition in standard:
		_add_dropdown_entry("+  %s  (%d)" % [deck.deck_name, deck.card_ids.size()],
			StringName(deck.deck_name), ENTRY_ADD, deck)

## Appends one dropdown item and its parallel (name, kind) bookkeeping, so an item's index always
## maps to the same entry in both arrays.
func _add_dropdown_entry(label: String, deck_name: StringName, kind: String, deck: DeckDefinition = null) -> void:
	_saved_decks_dropdown.add_item(label)
	_style_deck_entry(_saved_decks_dropdown, deck)
	_saved_deck_names.append(deck_name)
	_saved_deck_kinds.append(kind)

## Selecting a saved deck also chooses the deck used for play. Working edits still require Save.
func _activate_saved_deck(deck_name: StringName, xl: bool) -> void:
	if xl:
		DeckMgr.set_active_xl_deck(deck_name)
	else:
		DeckMgr.set_active_deck(deck_name)

## The developer editor selects shipped resources, so activate a saved copy of that selection.
func _activate_editor_deck(deck: DeckDefinition) -> void:
	var snapshot: DeckDefinition = deck.duplicate(true) as DeckDefinition
	var xl: bool = deck.card_ids.size() > DECK_SIZE
	var saved: DeckDefinition = DeckMgr.get_xl_deck(StringName(deck.deck_name)) if xl else DeckMgr.get_deck(StringName(deck.deck_name))
	if saved == null or saved.has_meta("dev_source"):
		snapshot.set_meta("dev_source", deck.resource_path)
	if saved != null and saved.profile_card_id in snapshot.card_ids:
		snapshot.profile_card_id = saved.profile_card_id
	if xl:
		if DeckMgr.save_xl_deck(snapshot) != OK:
			_show_status("Could not save '%s'. The previous saved deck is unchanged." % deck.deck_name, false)
			return
	else:
		if DeckMgr.save_deck(snapshot) != OK:
			_show_status("Could not save '%s'. The previous saved deck is unchanged." % deck.deck_name, false)
			return
	_activate_saved_deck(StringName(deck.deck_name), xl)

## Keeps the dropdown's ★ Active marker in sync when the active deck changes (here or elsewhere),
## preserving the current selection. Preserved BY NAME, not by index: the rebuild re-lists every
## saved deck, so a deck added or removed meanwhile would shift a remembered index onto a different
## deck — and the selection identifies the loaded deck.
func _queue_catalog_refresh() -> void:
	if not _catalog_refresh_pending:
		_catalog_refresh_pending = true
		_on_active_deck_changed.call_deferred(&"")

func _on_active_deck_changed(_deck_name: StringName) -> void:
	_catalog_refresh_pending = false
	if _saved_decks_dropdown == null:
		return
	var selected_index: int = _saved_decks_dropdown.selected
	var selected_name: StringName = &""
	if selected_index > 0 and selected_index <= _saved_deck_names.size() \
			and _saved_deck_kinds[selected_index - 1] == ENTRY_LOAD:
		selected_name = _saved_deck_names[selected_index - 1]
	_refresh_saved_decks_dropdown()
	_select_deck_in_dropdown(selected_name)
	_refresh_deck_headers()

## Shows a transient status message. ok=true renders green, ok=false renders amber.
func _show_status(message: String, ok: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

## Status text that PULSES, for a message the player asked for by pressing something that looked
## inert. A silent line change at the bottom of a busy panel is easy to miss — and if the press
## repeats the same blocker, the text does not change at all, so without the pulse the button would
## still read as doing nothing. Three quick fades cannot be missed and cost one tween.
func _flash_status(message: String, ok: bool) -> void:
	_show_status(message, ok)
	if _status_label == null or not is_inside_tree():
		return
	if _status_flash_tween != null and _status_flash_tween.is_valid():
		_status_flash_tween.kill()
	_status_label.modulate = Color.WHITE
	_status_flash_tween = create_tween()
	for _i: int in range(STATUS_FLASH_PULSES):
		_status_flash_tween.tween_property(_status_label, "modulate:a", 0.15, STATUS_FLASH_HALF)
		_status_flash_tween.tween_property(_status_label, "modulate:a", 1.0, STATUS_FLASH_HALF)

# ---------------------------------------------------------------------------
# Shop
# ---------------------------------------------------------------------------

## Buy price (copper doubloons) for a card — its full cost (per-card or rarity default).
func _card_buy_price(card_def: CardDefinition) -> int:
	return card_def.get_doubloon_cost()

## Sell price (copper doubloons) for a card — SHOP_SELL_RATIO of its buy price.
func _card_sell_price(card_def: CardDefinition) -> int:
	return int(_card_buy_price(card_def) * SHOP_SELL_RATIO)

## The campaign bounty tier that gates a rarity in the shop — matching StatsMgr's unlock track.
## Unlocking a tier's bounties unlocks every card of that rarity for purchase.
func _rarity_tier_id(rarity: int) -> String:
	match rarity:
		Constants.Rarity.ODD:
			return "odd"
		Constants.Rarity.RARE:
			return "rare"
		Constants.Rarity.EXOTIC:
			return "exotic"
		_:
			return "common"

## Whether a card may be bought or sold in the shop yet. A card's SEASON gates it first, then two
## independent unlock routes decide the rest:
##
##  0. THE SEASON — a card whose season the profile has not unlocked yet is not in the shop at all,
##     whatever its rarity and whoever owns a copy. A fresh profile sees only Season 25; Season 26
##     arrives with the Tournament bounty tier (25 Exotic wins); Season 27 is unreleased and only
##     the `opensesame` cheat reveals it. This gate runs BEFORE the ownership route below so a card
##     that leaked into the collection from a locked season (a mod, a cheat, an old save) can still
##     never be traded — the season is meant to be invisible, not half-visible.
##  1. OWNERSHIP — any card the player already holds a copy of is unlocked outright, whatever its
##     rarity. A Rare Icon won off the slot machine (or a tournament, a datashard, any other source)
##     used to stay invisible in the shop until the Rare bounty tier came in, so the player could
##     not sell — or buy another copy of — a card sitting in their own collection.
##  2. THE BOUNTY TRACK — clearing a rarity's campaign bounty tier unlocks EVERY card of that rarity
##     (Common from the start, then Odd / Rare / Exotic as the campaign progresses).
##
##  3. A BOUGHT UNLOCK — paying Constants.EXOTIC_ICON_UNLOCK_COST for one specific card
##     (StatsMgr.is_card_unlock_purchased). This is the guaranteed route to an Exotic Icon for a
##     player the slot machine has not favoured; it buys the RIGHT to buy the card, not a copy.
##
## Exotic Icons are outside route 2 by design: the bounty track never unlocks them wholesale, so
## only ownership (route 1) or a bought unlock (route 3) makes one purchasable.
func _is_card_unlocked(card_def: CardDefinition) -> bool:
	if _has_roster_shop_policy(): return roster_deck_library.is_shop_card_unlocked(card_def)
	if card_def == null:
		return false
	if not StatsMgr.is_season_unlocked(card_def.season):
		return false
	if CardCollectionMgr.has_card(card_def.id):
		return true
	if StatsMgr.is_card_unlock_purchased(card_def.id):
		return true
	# MOD cards are unlocked by INSTALLING the pack — there is no campaign track behind them. The
	# rarity gate below reads the card's own season's bounty counters, and Season.MOD has no board,
	# so every modded card above Common would have been listed in the shop and permanently
	# unbuyable. Their rarity still sets the price; it just cannot lock them.
	if card_def.season == Constants.Season.MOD:
		return true
	if card_def.rarity == Constants.Rarity.EXOTIC and card_def.card_class == Constants.CardClass.ICON:
		return false
	# The tier is read on the CARD'S OWN season: every season runs its own bounty track, so an S26
	# Rare needs S26's Rare tier cleared, not S25's. Clearing S25 opens the S26 board, not its cards.
	return StatsMgr.is_tier_unlocked(_rarity_tier_id(card_def.rarity), card_def.season)

## Whether a card may appear in the shop grid AT ALL, locked or not — the hard gate, separate from
## whether it can be bought (_is_card_unlocked).
##
## Only the SEASON gate is absolute: an unreached season is meant to be invisible, filter bar
## included, not merely unbuyable. Everything else the player has reached is listed, with the
## unbuyable ones greyed and labelled LOCKED so the shop shows what the card IS and what it would
## cost to open — which is the whole point of being able to buy an Exotic Icon's unlock. The
## browser's own UNLOCKED filter (on by default) is what keeps that clutter out of the way until
## the player asks for it.
func _is_card_visible_in_shop(card_def: CardDefinition) -> bool:
	if _has_roster_shop_policy(): return roster_deck_library.is_shop_card_visible(card_def)
	if card_def == null:
		return false
	return StatsMgr.is_season_unlocked(card_def.season)

## The browser's LOCKED test: a listed card the player cannot buy yet. The inverse of
## _is_card_unlocked, wrapped as its own name because the browser asks the question the other way
## round and a `not` in a Callable is not expressible.
func _is_card_locked_in_shop(card_def: CardDefinition) -> bool:
	return not _is_card_unlocked(card_def)

## Whether this card's shop unlock can be BOUGHT right now — a locked Exotic Icon whose rarity tier
## the player has already cleared. Before that tier the card is still listed and still locked, but
## the bounty track has to come first: the unlock is a shortcut past bad luck, not past the campaign.
func _can_purchase_unlock(card_def: CardDefinition) -> bool:
	if _has_roster_shop_policy(): return roster_deck_library.can_purchase_shop_unlock(card_def)
	if card_def == null or _is_card_unlocked(card_def):
		return false
	if card_def.rarity != Constants.Rarity.EXOTIC or card_def.card_class != Constants.CardClass.ICON:
		return false
	return StatsMgr.is_tier_unlocked(_rarity_tier_id(Constants.Rarity.EXOTIC), card_def.season)

## Human-readable reason a card can't be bought yet, for the Buy/Sell readout. Empty when unlocked.
## A season-locked card is normally filtered out of the grid entirely and so unreachable here; the
## season branch exists for the paths that can still select one (a stale selection, an owned copy).
## The remaining messages are only ever reached for cards the player does NOT own (owning one
## unlocks it above), so both name winning a copy as the alternative to the bounty track.
func _card_lock_reason(card_def: CardDefinition) -> String:
	if card_def == null or _is_card_unlocked(card_def):
		return ""
	if _has_roster_shop_policy(): return roster_deck_library.shop_card_lock_reason(card_def)
	if not StatsMgr.is_season_unlocked(card_def.season):
		return "Locked — Season %s cards are not available yet." % _season_label(card_def.season)
	if card_def.rarity == Constants.Rarity.EXOTIC and card_def.card_class == Constants.CardClass.ICON:
		if _can_purchase_unlock(card_def):
			return "Locked — win it, or pay %d doubloons to unlock it for purchase." % \
				Constants.EXOTIC_ICON_UNLOCK_COST
		return "Locked — clear the Exotic bounty tier to be able to unlock '%s' for purchase." \
			% card_def.card_name
	var rarity_name: String = Constants.Rarity.keys()[card_def.rarity].capitalize()
	return "Locked — clear the Season %s %s bounties, or win a copy, to trade %s cards." % [
		_season_label(card_def.season), rarity_name, rarity_name]

## The two-digit year a Season enum reads as in player-facing text ("26", "27"). Falls back to the
## raw enum value for Season.MOD and anything unrecognised — neither is ever season-locked, so that
## branch is unreachable from _card_lock_reason.
func _season_label(season: int) -> String:
	match season:
		Constants.Season.S25:
			return "25"
		Constants.Season.S26:
			return "26"
		Constants.Season.S27:
			return "27"
	return str(season)

## Updates the Shop tab's embedded card preview, "Owned: N" readout, Buy/Sell costs, and button
## enablement for the currently selected card. Safe to call regardless of the active tab.
func _refresh_shop_info() -> void:
	# In CARD EDITOR mode the detail view, the readout and both action buttons belong to the editor,
	# not to the shop selection — a browser selection change must not repaint them back to BUY / SELL.
	if _shop_editor_mode:
		return
	if _shop_owned_label == null:
		return
	if _selected_card_def == null:
		_shop_owned_label.text = "Select a card to buy or sell."
		_buy_cost_label.text = "0"
		_sell_cost_label.text = "0"
		_set_shop_button_enabled(_buy_button, false)
		_set_shop_button_enabled(_sell_button, false)
		if _shop_preview != null:
			_shop_preview.visible = false
		if _skin_row != null:
			_skin_row.visible = false
		return
	var owned: int = CardCollectionMgr.get_owned_count(_selected_card_def.id)
	_shop_owned_label.text = "Owned: %d" % owned
	_sell_cost_label.text = str(_card_sell_price(_selected_card_def))
	# Buy is gated by the card's rarity unlock (Exotic Icons by ownership or a bought unlock);
	# selling needs a copy.
	var unlocked: bool = _is_card_unlocked(_selected_card_def)
	# The left button does double duty. On a locked Exotic Icon whose Exotic tier the player has
	# cleared it becomes UNLOCK at the flat unlock price — buying the RIGHT to buy the card. Once
	# that is paid (or a copy is won) it reverts to BUY at the card's own price, so the two-step is
	# visible in one place rather than hidden behind a disabled button.
	var unlock_mode: bool = _can_purchase_unlock(_selected_card_def)
	_buy_title_label.text = "UNLOCK" if unlock_mode else "BUY"
	_buy_cost_label.text = str(Constants.EXOTIC_ICON_UNLOCK_COST if unlock_mode
		else _card_buy_price(_selected_card_def))
	_set_shop_button_enabled(_buy_button, unlocked or unlock_mode)
	_set_shop_button_enabled(_sell_button, owned > 0)
	# Surface why a locked card can't be bought yet, so the disabled Buy button isn't a mystery.
	# In unlock mode the button itself says what it does, so the reason line stays for the cards
	# that genuinely cannot be opened yet.
	if unlocked or unlock_mode:
		_shop_status_label.text = ""
	else:
		_show_shop_status(_card_lock_reason(_selected_card_def), false)
	if _shop_preview != null:
		var inst: TCGCardInstance = TCGCardInstance.create_from_definition(_selected_card_def, true)
		_shop_preview.update_card(inst)
		_shop_preview.apply_guild_style(_selected_card_def.faction)
		_shop_preview.visible = true
	_refresh_skin_scroller()

## Updates the card-art skin scroller for the selected card: shows it only when the card has more
## than one selectable (unlocked + art-present) skin, and labels it with the active skin's name.
func _refresh_skin_scroller() -> void:
	if _skin_row == null:
		return
	if _selected_card_def == null:
		_skin_row.visible = false
		return
	var skins: Array = CardSkinMgr.get_selectable_skins_for_card(_selected_card_def.id)
	_skin_row.visible = skins.size() > 1
	var active: StringName = CardSkinMgr.get_active_skin(_selected_card_def.id)
	_skin_label.text = "Skin: %s" % CardDatabase.get_skin_display_name(active)

## Cycles the selected card's active art skin by `dir` (+1 next / -1 prev), wrapping around,
## and refreshes the preview. ART ONLY — no stats or economy change. Persisted via CardSkinMgr.
func _on_skin_cycle(dir: int) -> void:
	if _selected_card_def == null:
		return
	var skins: Array = CardSkinMgr.get_selectable_skins_for_card(_selected_card_def.id)
	if skins.size() <= 1:
		return
	var current: StringName = CardSkinMgr.get_active_skin(_selected_card_def.id)
	var idx: int = skins.find(current)
	if idx < 0:
		idx = 0
	idx = wrapi(idx + dir, 0, skins.size())
	CardSkinMgr.set_active_skin(_selected_card_def.id, skins[idx])
	_refresh_shop_info()

func _on_buy_pressed() -> void:
	if _selected_card_def == null:
		return
	# The button is UNLOCK, not BUY, on a locked Exotic Icon whose tier is cleared — pay for the
	# right to buy the card rather than for a copy of it.
	if _can_purchase_unlock(_selected_card_def):
		_purchase_card_unlock()
		return
	# Enforce the rarity/ownership gate even if the button was somehow triggered while locked.
	if not _is_card_unlocked(_selected_card_def):
		_show_shop_status(_card_lock_reason(_selected_card_def), false)
		return
	var price: int = _card_buy_price(_selected_card_def)
	var result := ShopTransactionService.buy(_selected_card_def.id, price, str(ProfileMgr.get_profile_id()))
	if result != OK:
		var reason := "Not enough doubloons" if result == ERR_UNAVAILABLE else "The purchase could not be saved (%s)" % error_string(result)
		_show_shop_status("Not enough doubloons — '%s' costs %d." % [
			_selected_card_def.card_name, price] if result == ERR_UNAVAILABLE else "%s. Reopen the Shop to recover it." % reason, false)
		return
	_refresh_shop_info()
	_refresh_shop_visibility()
	_show_shop_status("Bought '%s' for %d doubloons." % [
		_selected_card_def.card_name, price], true)
	# Buying cards can complete a collection achievement (e.g. "Collect all Season 25 common
	# cards"); re-check so the unlock and its popup fire immediately.
	get_node("/root/AchievementMgr").check_all()

## Buys the selected card's SHOP UNLOCK: spends Constants.EXOTIC_ICON_UNLOCK_COST and records it,
## which makes that one card purchasable at its normal price. Grants no copy — the player still buys
## the card afterwards, and the button reverts to BUY to say so.
##
## ShopTransactionService commits currency and the stats entitlement as one recoverable exchange.
func _purchase_card_unlock() -> void:
	var cost: int = Constants.EXOTIC_ICON_UNLOCK_COST
	var result := ShopTransactionService.unlock(_selected_card_def.id, cost, str(ProfileMgr.get_profile_id()))
	if result == ERR_UNAVAILABLE:
		_show_shop_status("Not enough doubloons — unlocking '%s' costs %d." % [
			_selected_card_def.card_name, cost], false)
		return
	if result == ERR_ALREADY_EXISTS:
		_refresh_shop_info()
		return
	if result != OK:
		_show_shop_status("The unlock could not be saved (%s). Reopen the Shop to recover it." % error_string(result), false)
		return
	_refresh_shop_info()
	_refresh_shop_visibility()
	_show_shop_status("Unlocked '%s' — it can now be bought for %d doubloons." % [
		_selected_card_def.card_name, _card_buy_price(_selected_card_def)], true)

func _on_sell_pressed() -> void:
	if _selected_card_def == null:
		return
	if not CardCollectionMgr.has_card(_selected_card_def.id):
		_show_shop_status("You don't own '%s'." % _selected_card_def.card_name, false)
		return
	var price: int = _card_sell_price(_selected_card_def)
	var result := ShopTransactionService.sell(_selected_card_def.id, price, str(ProfileMgr.get_profile_id()))
	if result != OK:
		_show_shop_status("The sale could not be saved (%s). Reopen the Shop to recover it." % error_string(result), false)
		return
	_refresh_shop_info()
	_refresh_shop_visibility()
	_show_shop_status("Sold '%s' for %d doubloons." % [
		_selected_card_def.card_name, price], true)

## Re-runs the shop grid's unlock filter after the collection changed. Ownership is one of the two
## unlock routes, so selling the last copy of a card whose rarity tier is still locked has to take it
## back out of the grid (and a card bought back re-enters it).
func _refresh_shop_visibility() -> void:
	if _inventory_browser != null and _active_tab == Tab.SHOP:
		_inventory_browser.refresh_visibility()

## Shows a transient Shop status message. ok=true renders green, ok=false renders amber.
func _show_shop_status(message: String, ok: bool) -> void:
	_shop_status_label.text = message
	_shop_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))

# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	if not _autosave_player_deck(): return
	_hide_detail_preview()
	back_requested.emit()

# ---------------------------------------------------------------------------
# Deck Editor tab — edit shipped DeckDefinition .tres files (developer tool)
#
# A third tab sharing this scene's catalogue grid (so opening it never reloads the ~10s catalogue).
# Where the Deck Builder edits the player's owned-card custom deck, the Deck Editor edits the hand-
# authored decks that ship with the game and writes each change straight back to its .tres — with no
# ownership, copy, or composition caps, and the full cross-season catalogue on the left.
# ---------------------------------------------------------------------------

## Deck Editor tab's controls (in the left column's CONTROLS page, shown only while this tab is
## active): a deck picker grouped by source directory, a deck-name field, and the Save-to-.tres /
## Reload / Clear actions.
func _setup_editor_controls_row() -> void:
	_editor_controls_row = VBoxContainer.new()
	_editor_controls_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_controls_row.add_theme_constant_override("separation", 8)

	# Deck picker: choosing an entry loads that shipped deck's .tres into the editor.
	_deck_picker = DeckPickerButton.new()
	# Same responsive grid-picker button as the saved-deck selector.
	_deck_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_picker.item_selected.connect(_on_editor_deck_chosen)
	_deck_picker.clip_text = true

	_editor_deck_name_edit = LineEdit.new()
	_editor_deck_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_deck_name_edit.placeholder_text = "Deck name"
	_editor_deck_name_edit.select_all_on_focus = true
	_editor_deck_name_edit.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_editor_controls_row.add_child(_editor_deck_name_edit)

	_editor_save_button = Button.new()
	_editor_save_button.text = "Save to .tres"
	MenuStyle.style_menu_button(_editor_save_button, 15, 0, 40)
	# Saving writes to disk — color it green so it reads as the commit action.
	MenuStyle.apply_button_palette(_editor_save_button, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
	_editor_save_button.disabled = true
	_editor_save_button.pressed.connect(_on_editor_save_pressed)
	_editor_controls_row.add_child(_editor_save_button)

	_editor_reload_button = Button.new()
	_editor_reload_button.text = "Reload"
	_editor_reload_button.tooltip_text = "Reload this deck from disk, discarding unsaved edits."
	MenuStyle.style_menu_button(_editor_reload_button, 15, 0, 40)
	_editor_reload_button.disabled = true
	_editor_reload_button.pressed.connect(_on_editor_reload_pressed)
	_editor_controls_row.add_child(_editor_reload_button)

	_editor_clear_button = Button.new()
	_editor_clear_button.text = "Clear All"
	MenuStyle.style_menu_button(_editor_clear_button, 15, 0, 40)
	# Clear All wipes the whole deck — color it red so it reads as destructive.
	MenuStyle.apply_button_palette(_editor_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	_editor_clear_button.disabled = true
	_editor_clear_button.pressed.connect(_on_editor_clear_pressed)
	_editor_controls_row.add_child(_editor_clear_button)

	var stats_button: Button = Button.new()
	stats_button.text = "Deck Stats"
	stats_button.tooltip_text = "Charts and balance metrics for this deck — and compare it against any other deck."
	MenuStyle.style_menu_button(stats_button, 15, 0, 40)
	stats_button.pressed.connect(_on_deck_stats_pressed)
	_editor_controls_row.add_child(stats_button)

	_normalize_controls_row(_editor_controls_row)

	# Core metadata is loaded only when its picker/editor is requested.

## Deck Editor tab's right panel: a live grid of the cards in the shipped deck being edited.
## Double-click a card here to remove a copy. Separate from the Deck Builder's deck grid so each
## tab keeps its own working deck.
func _setup_editor_section(parent: VBoxContainer) -> void:
	if _editor_picker_entries.is_empty():_refresh_editor_deck_picker()
	_editor_section = VBoxContainer.new()
	_editor_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_section.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor_section.add_theme_constant_override("separation", 4)

	var header: HBoxContainer = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	header.add_theme_constant_override("separation", 10)
	_deck_picker.custom_minimum_size.y = 64
	_deck_picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	header.add_child(_deck_picker)

	_editor_header = DeckHeader.new()
	_editor_header.portrait_selected.connect(_on_deck_portrait_selected.bind(true))
	header.add_child(_editor_header)

	_editor_section.add_child(header)
	header.hide()
	_editor_bar=preload("res://shared/ui/unified_deck_bar.gd").new();_editor_section.add_child(_editor_bar)
	_editor_bar.pressed.connect(_open_unified_config.bind(true))


	# The deck grid: a card browser seeded with just the deck's cards (set before it enters the tree
	# so it never instantiates the full catalogue). No filter bar — a deck is small.
	_editor_grid_browser = CardBrowserController.create_view()
	_editor_grid_browser.menu_tiles = true
	_editor_grid_browser.set_builtin_filters_enabled(false)
	_editor_grid_browser.set_card_source([])
	_editor_grid_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_grid_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No floating hover preview — the deck grid is a plain editing surface.
	_editor_grid_browser.set_owns_hover_preview(false)
	_editor_grid_browser.card_double_clicked.connect(_on_editor_deck_card_double_clicked)
	_editor_grid_browser.card_right_clicked.connect(_on_card_right_clicked)
	# Clicking a deck card makes the deck grid the active selection grid (mouse mirrors TAB).
	_editor_grid_browser.card_selected.connect(_on_deck_grid_card_selected)
	_editor_section.add_child(_editor_grid_browser)
	_editor_grid_browser.set_filter_bar_visible(false)
	_editor_grid_browser.set_count_label_visible(false)
	# Size deck cards to fit 4 across this 40%-wide panel.
	_editor_grid_browser.set_target_columns(4)

	_editor_status_label = Label.new()
	# keep_color: status messages carry their own success/error colour.
	UITextStandard.attach(_editor_status_label, UITextStandard.Role.CAPTION,
		{"base_size": 12, "keep_color": true})
	_editor_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_editor_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_editor_status_label.custom_minimum_size.y = 26
	_editor_section.add_child(_editor_status_label)

	# This tab's own pillar readout, pinned to the bottom of its deck panel — independent of the
	# Deck Builder tab's, because the two tabs hold independent working decks.
	_editor_pillar_strip = DeckPillarStrip.new()
	_editor_section.add_child(_editor_pillar_strip);_editor_pillar_strip.hide()

	parent.add_child(_editor_section)

	_refresh_editor_deck_grid()

## Double-clicking a catalogue card adds a copy to the deck being edited. No ownership, copy, or
## composition caps — this is a developer tool, so any card may be added freely.
func _add_card_to_editor_deck(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if _editor_deck_path.is_empty() and _editor_saved_source == null:
		_show_editor_status("Pick a deck to edit first.", false)
		return
	if _reject_generated_s25_edit():
		return
	_editor_deck_card_ids.append(card_def.id)
	_refresh_editor_deck_grid()

## Double-clicking a card in the editor's deck grid removes one copy of it.
func _on_editor_deck_card_double_clicked(card_def: CardDefinition) -> void:
	if _reject_generated_s25_edit():
		return
	var index: int = _editor_deck_card_ids.find(card_def.id)
	if index < 0:
		return
	_editor_deck_card_ids.remove_at(index)
	_refresh_editor_deck_grid()

func _on_editor_clear_pressed() -> void:
	if _reject_generated_s25_edit():
		return
	if _editor_deck_card_ids.is_empty():
		return
	_editor_deck_card_ids.clear()
	_refresh_editor_deck_grid()
	_show_editor_status("Cleared the deck — save to write the empty deck, or reload to undo.", true)

## Rebuilds the editor's deck grid from _editor_deck_card_ids and refreshes its count readout. Card
## IDs not in the database (e.g. stale test decks) can't be shown but stay in the working list and
## are preserved on save; the header flags how many are hidden so they aren't a mystery.
func _refresh_editor_deck_grid() -> void:
	var defs: Array = []
	for cid: StringName in _editor_deck_card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card != null:
			defs.append(card)
	if _editor_grid_browser != null:
		_editor_grid_browser.set_card_source(defs)

	_refresh_deck_headers()

	var has_deck: bool = not _editor_deck_path.is_empty() or _editor_saved_source != null
	if _editor_clear_button != null:
		_editor_clear_button.disabled = _editor_deck_card_ids.is_empty()
	if _editor_save_button != null:
		_editor_save_button.disabled = not has_deck
	if _editor_reload_button != null:
		_editor_reload_button.disabled = not has_deck
	# Live metrics: this tab's pillar strip and (if showing) the Deck Stats panel track every edit.
	if _editor_pillar_strip != null:
		_editor_pillar_strip.update_from_ids(_editor_deck_card_ids)
	if _stats_return_tab == Tab.DECK_EDITOR:
		_refresh_stats_panel_if_live()

## Rebuilds the deck picker from the shipped deck directories, grouped by source with a separator
## per group. Pass a path to re-select that deck after the rebuild (e.g. after a rename-and-save);
## otherwise the leading "Select a deck…" placeholder is selected.
func _refresh_editor_deck_picker(select_path: String = "") -> void:
	_deck_picker.clear()
	_editor_picker_entries.clear()
	# Index 0: a non-deck placeholder so the picker opens on no selection.
	_deck_picker.add_item("Select a deck to edit…")
	_editor_picker_entries.append({"path": ""})

	var select_index: int = -1
	for dir_info: Dictionary in shipped_deck_dirs():
		var dir_path: String = dir_info["path"]
		var files: PackedStringArray = _list_tres(dir_path)
		if files.is_empty():
			continue
		# A separator heads each group. Separators are non-selectable but still occupy an index, so
		# _editor_picker_entries gets a matching empty-path entry to stay parallel with the items.
		_deck_picker.add_separator(dir_info["label"])
		_editor_picker_entries.append({"path": ""})
		for fname: String in files:
			var full: String = dir_path + fname
			var deck: DeckDefinition = load(full) as DeckDefinition
			var dname: String = deck.deck_name if deck != null and not deck.deck_name.is_empty() else fname
			var generated: bool = _s25_exotic_source_path(full) != ""
			_deck_picker.add_item("%s%s" % ["[GENERATED]  " if generated else "", dname])
			_style_deck_entry(_deck_picker, deck)
			_editor_picker_entries.append({"path": full})
			if full == select_path:
				select_index = _deck_picker.item_count - 1

	if select_index >= 0:
		_deck_picker.select(select_index)
	else:
		_deck_picker.select(0)

## Returns sorted relative .tres paths recursively, including faction archetype folders. Exported builds expose resources as ".remap"
## stubs, so a "<name>.tres.remap" is normalized back to "<name>.tres" and de-duplicated.
func _list_tres(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for path: String in ResourceLibrary.list_resource_paths(dir_path, true):
		out.append(path.trim_prefix(dir_path))
	out.sort()
	return out

## Loads the deck chosen in the picker into the editor (placeholder / separators are no-ops).
func _on_editor_deck_chosen(index: int) -> void:
	if index < 0 or index >= _editor_picker_entries.size():
		return
	var path: String = _editor_picker_entries[index].get("path", "")
	if path.is_empty():
		return
	_load_editor_deck_from_path(path)

## Loads a deck's .tres into the editor. force_disk re-reads the file past the resource cache
## (used by Reload to drop unsaved edits even if another system holds the cached resource).
func _load_editor_deck_from_path(path: String, force_disk: bool = false) -> void:
	var deck: DeckDefinition
	if force_disk:
		deck = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as DeckDefinition
	else:
		deck = load(path) as DeckDefinition
	if deck == null:
		_show_editor_status("Could not load %s." % path.get_file(), false)
		return
	_editor_saved_source=null
	_activate_editor_deck(deck)
	_editor_deck_path = path
	_editor_deck_card_ids = deck.card_ids.duplicate()
	_editor_deck_name_edit.text = deck.deck_name
	_hide_detail_preview()
	_refresh_editor_deck_grid()
	var source_path: String = _s25_exotic_source_path(path)
	if source_path != "":
		_show_editor_status(
			"Generated deck (read-only). Edit %s in the EXOTIC group; campaign sync derives this tier from it."
			% source_path.get_file(), false)
	else:
		_show_editor_status("Editing '%s' (%s)." % [deck.deck_name, path.get_file()], true)

func _on_editor_save_pressed() -> void:
	if _editor_saved_source != null:
		var draft: DeckDefinition=_editor_saved_source.duplicate(true)
		draft.deck_name=_editor_deck_name_edit.text.strip_edges()
		if draft.deck_name.is_empty():_show_editor_status("Enter a deck name before saving.",false);return
		draft.card_ids=_editor_deck_card_ids.duplicate()
		var error: int=DeckMgr.save_xl_deck(draft) if _editor_saved_xl else DeckMgr.save_deck(draft)
		if error==OK:_editor_saved_source=draft;_refresh_saved_decks_dropdown()
		_show_editor_status("Saved player deck." if error==OK else "Save failed.",error==OK)
		return
	if _editor_deck_path.is_empty():
		_show_editor_status("Pick a deck to edit before saving.", false)
		return
	if _reject_generated_s25_edit():
		return
	var deck_name: String = _editor_deck_name_edit.text.strip_edges()
	if deck_name.is_empty():
		_show_editor_status("Enter a deck name before saving.", false)
		return
	var saved: Dictionary = DeckSaveWorkflow.save_core(_editor_deck_path, deck_name, _editor_deck_card_ids)
	var err: int = saved.error
	if err != OK:
		_show_editor_status("Save failed (error %d). The project files may be read-only." % err, false)
		return
	var deck: DeckDefinition = saved.deck
	_activate_editor_deck(deck)
	_show_editor_status("Saved '%s' (%d cards) to %s." % [
		deck_name, deck.card_ids.size(), _editor_deck_path.get_file()], true)
	# Re-list so a renamed deck shows its new name in the picker, keeping it selected.
	_refresh_editor_deck_picker(_editor_deck_path)


## Returns the authored Exotic source for a generated S25 campaign deck, or an empty string for a
## directly-authored deck. The basename is shared across the tier folders by contract.
static func _s25_exotic_source_path(path: String) -> String:
	for generated_dir: String in S25_GENERATED_DECK_DIRS:
		if path.begins_with(generated_dir):
			return S25_EXOTIC_DECK_DIR + path.get_file()
	return ""


## Stops a Deck Editor mutation that the campaign sync would overwrite, with an actionable path to
## the real source. The Save button remains pressable so keyboard/mouse users receive this reason
## instead of a disabled control with no explanation.
func _reject_generated_s25_edit() -> bool:
	var source_path: String = _s25_exotic_source_path(_editor_deck_path)
	if source_path == "":
		return false
	_show_editor_status(
		"This S25 deck is generated and cannot be edited directly. Edit %s under EXOTIC instead."
		% source_path.get_file(), false)
	return true

func _on_editor_reload_pressed() -> void:
	if _editor_saved_source != null:
		_editor_deck_card_ids=_editor_saved_source.card_ids.duplicate();_editor_deck_name_edit.text=_editor_saved_source.deck_name
		_refresh_editor_deck_grid();return
	if _editor_deck_path.is_empty():
		_show_editor_status("Pick a deck to edit first.", false)
		return
	_load_editor_deck_from_path(_editor_deck_path, true)
	_show_editor_status("Reloaded '%s' from disk." % _editor_deck_path.get_file(), true)

## Shows a transient Deck Editor status message. ok=true renders green, ok=false renders amber.
func _show_editor_status(message: String, ok: bool) -> void:
	if _editor_status_label == null:
		return
	_editor_status_label.text = message
	_editor_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))


## Use the same representative creature as the deck profile surfaces.
func _style_deck_entry(picker: DeckPickerButton, deck: DeckDefinition) -> void:
	if deck != null:
		picker.set_item_deck(picker.item_count - 1, deck)


## Portrait choices belong to the saved active selection, independent of pending card edits.
func _portrait_source(editor: bool) -> DeckDefinition:
	if editor and _editor_saved_source != null:return _editor_saved_source
	if editor:
		if _editor_deck_path.is_empty():
			return null
		var source: DeckDefinition = load(_editor_deck_path) as DeckDefinition
		if source == null:
			return null
		return DeckMgr.get_xl_deck(StringName(source.deck_name)) if source.card_ids.size() > DECK_SIZE else DeckMgr.get_deck(StringName(source.deck_name))
	if _saved_decks_dropdown == null:
		return null
	var index: int = _saved_decks_dropdown.selected - 1
	if index < 0 or index >= _saved_deck_names.size() or _saved_deck_kinds[index] != ENTRY_LOAD:
		return null
	return DeckMgr.get_xl_deck(_saved_deck_names[index]) if _xl_mode else DeckMgr.get_deck(_saved_deck_names[index])

func _refresh_deck_headers() -> void:
	if _deck_header != null:
		_deck_header.refresh(_deck_card_ids, _deck_size_limit(), _portrait_source(false))
	if _editor_header != null:
		var source: DeckDefinition = _portrait_source(true)
		var limit: int = DECK_SIZE * 2 if source != null and source.card_ids.size() > DECK_SIZE else DECK_SIZE
		_editor_header.refresh(_editor_deck_card_ids, limit, source)

	if is_instance_valid(_deck_bar):
		var deck: DeckDefinition=_portrait_source(false)
		_deck_bar.display(deck.deck_name if deck != null else "Choose deck",_deck_header._portrait.texture,Color("7f8399"))
	if is_instance_valid(_editor_bar):
		_editor_bar.display(_editor_deck_name_edit.text if not _editor_deck_name_edit.text.is_empty() else "Choose deck",_editor_header._portrait.texture,Color("7f8399"))

	_refresh_config_composition()

func _on_deck_portrait_selected(card_id: StringName, editor: bool) -> void:
	var deck: DeckDefinition = _portrait_source(editor)
	if deck == null:
		return
	var xl: bool = deck.card_ids.size() > DECK_SIZE if editor else _xl_mode
	var working_ids: Array[StringName] = _editor_deck_card_ids if editor else _deck_card_ids
	var error: Error = DeckMgr.set_deck_profile_card(StringName(deck.deck_name), card_id, xl, working_ids)
	var message: String = "Deck portrait saved." if error == OK else "Could not save the deck portrait."
	if editor:
		_show_editor_status(message, error == OK)
	else:
		_show_status(message, error == OK)

func _on_deck_profile_changed(_name: StringName, _xl: bool) -> void:
	var source: DeckDefinition = _portrait_source(false)
	var selected_name: StringName = StringName(source.deck_name) if source != null else &""
	_refresh_saved_decks_dropdown()
	_select_deck_in_dropdown(selected_name)
	if _deck_picker != null:
		_refresh_editor_deck_picker(_editor_deck_path)
	_refresh_deck_headers()


func _on_deck_panel_expanded(expanded: bool) -> void:
	var columns: int = 8 if expanded else 4
	var width_scale: float = 2.0 if expanded else 1.0
	if _deck_grid_browser != null:
		_deck_grid_browser.set_target_columns(columns, width_scale)
	if _editor_grid_browser != null:
		_editor_grid_browser.set_target_columns(columns, width_scale)


## Core TCG and TD are the mounted responsive backport consumers. Other roster hosts retain the
## established shell allocation until their own floor/narrow geometry is explicitly exercised.
func _uses_responsive_catalogue() -> bool:
	return roster_favorites or game_context in [DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONS_TD]

func _has_roster_shop_policy() -> bool:
	return roster_mode and roster_deck_library != null and roster_deck_library.has_method("is_shop_card_unlocked")

func _refresh_roster_shop() -> void:
	if _inventory_browser == null: return
	if roster_deck_library.has_method("is_season_unlocked"):
		_inventory_browser.set_season_visibility(roster_deck_library.is_season_unlocked)
	_inventory_browser.refresh_visibility()
	_refresh_shop_info()

var _deck_bar: Button
var _editor_bar: Button
var _unified_config: Control
var _config_moved: Array=[]
var _editor_saved_source: DeckDefinition
var _editor_saved_xl:=false

var _config_identity:DeckHeader
var _composition_labels:Dictionary={}
var _config_format:Button
var _config_is_editor:=false

func _move_config_node(node:Control,parent:Node)->void:
	_config_moved.append([node,node.get_parent(),node.get_index(),node.visible,node.has_meta("design_main_action"),node.custom_minimum_size,node.size_flags_vertical])
	if node is Button:node.set_meta("design_main_action",true)
	node.reparent(parent);node.show()

func _open_unified_config(editor: bool) -> void:
	if is_instance_valid(_unified_config):return
	_config_is_editor=editor
	_unified_config=preload("res://shared/ui/deck_config_popup.gd").new();add_child(_unified_config)
	_unified_config.closed.connect(_close_unified_config)
	var controls:Control=_editor_controls_row if editor else _deck_controls_row
	var stats:Control=_editor_pillar_strip if editor else _pillar_strip
	var identity:DeckHeader=_editor_header if editor else _deck_header
	_config_identity=identity
	var name_field:LineEdit=_editor_deck_name_edit if editor else _deck_name_edit
	var save:Button=_editor_save_button if editor else _save_button
	var clear:Button=_editor_clear_button if editor else _clear_button
	_move_config_node(identity,_unified_config.body)
	_move_config_node(identity.count_button,_unified_config.body);identity.count_button.hide()
	var name_row:=HBoxContainer.new();name_row.add_theme_constant_override("separation",16);_unified_config.controls.add_child(name_row)
	_move_config_node(identity.portrait_button,name_row);_move_config_node(name_field,name_row)
	_unified_config.large_portrait=identity.portrait_button
	_unified_config._layout()
	name_field.custom_minimum_size=Vector2(0,62);name_field.add_theme_font_size_override("font_size",26)
	name_field.size_flags_horizontal=Control.SIZE_EXPAND_FILL;name_field.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	if not editor:
		_move_config_node(_xl_toggle_button,_unified_config.controls)
		MenuStyle.style_menu_button(_xl_toggle_button,24,0,62)
	else:
		_config_format=Button.new();_config_format.disabled=true
		MenuStyle.style_menu_button(_config_format,24,0,62);_unified_config.controls.add_child(_config_format)
		_config_format.text="Format: XL" if (_editor_saved_xl if _editor_saved_source!=null else _editor_deck_card_ids.size()>DECK_SIZE) else "Format: Standard"
	var stats_button:=Button.new();stats_button.text="Deck Stats";MenuStyle.style_menu_button(stats_button,24,0,62)
	stats_button.pressed.connect(func():_close_unified_config();_on_deck_stats_pressed());_unified_config.controls.add_child(stats_button)
	for button:Button in [save,clear]:
		_move_config_node(button,_unified_config.controls);MenuStyle.style_menu_button(button,24,0,62)
	MenuStyle.apply_button_palette(save,Color("2e8b2e"),Color("36a336"),Color("236b23"),Color("2a4a2a"))
	MenuStyle.apply_button_palette(clear,Color("a02323"),Color("c62f2f"),Color("7a1a1a"),Color("5a2a2a"))
	var load_button:=Button.new();load_button.text="LOAD DECK";MenuStyle.style_menu_button(load_button,24,0,62)
	_unified_config.controls.add_child(load_button);load_button.pressed.connect(_open_unified_saved.bind(editor))
	# Other authoring actions remain on the right; no action is discarded.
	for node in controls.get_children().duplicate():
		if node is Button and node.text!="Deck Stats":
			_move_config_node(node,_unified_config.body);MenuStyle.style_menu_button(node,24,0,62)
	var title:=Label.new();title.text="DECK COMPOSITION";title.add_theme_font_size_override("font_size",26)
	title.add_theme_color_override("font_color",MenuStyle.POPUP_BORDER_GOLD);_unified_config.body.add_child(title)
	_composition_labels.clear()
	for key in identity.class_counts():
		var row:=HBoxContainer.new();var label:=Label.new();label.text=key;label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;label.add_theme_font_size_override("font_size",24);row.add_child(label)
		var value:=Label.new();value.add_theme_font_size_override("font_size",26);row.add_child(value)
		_composition_labels[key]=value;_unified_config.body.add_child(row)
	if stats!=null:_move_config_node(stats,_unified_config.body)
	for node in _unified_config.controls.get_children():
		if node is Button:
			node.text=node.text.to_upper();node.size_flags_horizontal=Control.SIZE_EXPAND_FILL;node.size_flags_vertical=Control.SIZE_EXPAND_FILL
	for node in _unified_config.body.get_children():
		if node is Button:
			node.text=node.text.to_upper();node.size_flags_horizontal=Control.SIZE_EXPAND_FILL;node.size_flags_vertical=Control.SIZE_EXPAND_FILL
	_unified_config.columns.custom_minimum_size.y=maxf(0,_unified_config.panel.size.y-88)
	_refresh_config_composition()

func _refresh_config_composition()->void:
	if not is_instance_valid(_unified_config) or not is_instance_valid(_config_identity):return
	var counts:Dictionary=_config_identity.class_counts()
	for key in _composition_labels:
		var label:Label=_composition_labels[key]
		if is_instance_valid(label):label.text=str(counts.get(key,0))

func _close_unified_config() -> void:
	if not is_instance_valid(_unified_config):return
	for record: Array in _config_moved:
		var node: Control=record[0]
		if node is Button and not record[4]:node.remove_meta("design_main_action")
		node.custom_minimum_size=record[5];node.size_flags_vertical=record[6]
		node.reparent(record[1]);record[1].move_child(node,mini(record[2],record[1].get_child_count()-1));node.visible=record[3]
	_config_moved.clear();_composition_labels.clear();_config_identity=null;_config_format=null;_unified_config.queue_free();_unified_config=null

func _unified_entries() -> Array:
	if _editor_picker_entries.is_empty():_refresh_editor_deck_picker()
	var entries: Array=[]
	for xl: bool in [false,true]:
		var decks: Array=DeckMgr.get_all_xl_decks() if xl else DeckMgr.get_all_decks()
		for deck: DeckDefinition in decks:
			if deck.has_meta("dev_source"):continue
			entries.append({"key":"saved:"+str(xl)+":"+deck.deck_name,"label":deck.deck_name,"deck":deck,"is_core":false,"xl":xl})
	for entry: Dictionary in _deck_picker._catalog_entries():
		var core: Dictionary=entry.duplicate();core.is_core=true;core.key="core:"+core.deck.resource_path;entries.append(core)
	return entries

func _open_unified_saved(editor: bool) -> void:
	_unified_config.open_saved(_unified_entries(),"",func(entry):_choose_unified(entry,editor),func(entry):_choose_unified(entry,true),"IconsTCG")

func _choose_unified(entry: Dictionary, editor: bool) -> void:
	if editor and not DevTools.is_dev_tools_enabled():return
	var action:=func():
		_close_unified_config()
		var deck: DeckDefinition=entry.deck
		if not editor:_apply_loaded_deck(deck);return
		_set_active_tab(Tab.DECK_EDITOR)
		if bool(entry.is_core):_load_editor_deck_from_path(deck.resource_path)
		else:
			_activate_saved_deck(StringName(deck.deck_name),bool(entry.xl))
			_editor_saved_source=deck.duplicate(true);_editor_saved_xl=bool(entry.xl);_editor_deck_path=""
			_editor_deck_card_ids=deck.card_ids.duplicate();_editor_deck_name_edit.text=deck.deck_name;_refresh_editor_deck_grid()
	var source: DeckDefinition=_portrait_source(true)
	if editor and source!=null and (_editor_deck_card_ids!=source.card_ids or _editor_deck_name_edit.text!=source.deck_name):
		var dialog:=StyledConfirmDialog.new();add_child(dialog);dialog.setup("UNSAVED DECK","Discard the current deck edits?","DISCARD","KEEP EDITING")
		dialog.confirmed.connect(func():dialog.queue_free();action.call());dialog.canceled.connect(dialog.queue_free);dialog.popup()
	else:action.call()


const PLAYER_DRAFT_FILE := "tcg_deck_draft.json"
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_autosave_player_deck()

## Card mutations remain in memory. Boundary saves preserve unfinished lists as a recoverable draft.
func _autosave_player_deck() -> bool:
	if roster_mode or _deck_name_edit == null or not is_instance_valid(_deck_name_edit) or not _player_deck_session.dirty: return true
	if not _player_deck_session.valid or _player_deck_session.profile_id != str(ProfileMgr.get_profile_id()): return false
	var json_store = preload("res://shared/util/profile_json.gd")
	var draft_path := ProfileMgr.get_profile_path(PLAYER_DRAFT_FILE)
	if _deck_save_blockers().is_empty():
		var source := _portrait_source(false)
		var saved: DeckDefinition = _player_deck_session.save(_deck_name_edit.text.strip_edges(), source.profile_card_id if source != null else &"", DeckMgr, ProfileMgr.get_profile_id())
		if saved == null:
			_show_status("Deck could not be saved. Please retry before leaving.", false)
			return false
		if FileAccess.file_exists(draft_path): return json_store.write(draft_path, {"version": 1, "pending": false}) == OK
		return true
	var draft := {"version": 1, "pending": true, "name": _deck_name_edit.text, "xl": _xl_mode, "cards": Array(_deck_card_ids)}
	var existing: Dictionary = json_store.read(draft_path)
	if existing.error == OK and existing.data == draft: return true
	var result: int = json_store.write(draft_path, draft)
	if result != OK: _show_status("Deck draft could not be saved. Please retry before leaving.", false)
	return result == OK

func _restore_player_draft() -> void:
	if roster_mode or _deck_name_edit == null: return
	var loaded := preload("res://shared/util/profile_json.gd").read(ProfileMgr.get_profile_path(PLAYER_DRAFT_FILE))
	if loaded.error != OK or loaded.data.get("version") != 1 or not loaded.data.get("pending", false): return
	var draft: Dictionary = loaded.data
	if not draft.get("cards") is Array or not draft.get("name") is String or not draft.get("xl") is bool: return
	var ids: Array[StringName] = []
	for id in draft.cards:
		if not id is String or CardDatabase.get_card(StringName(id)) == null: return
		ids.append(StringName(id))
	_set_xl_mode(draft.xl)
	_player_deck_session.replace(ids)
	_deck_name_edit.text = draft.name
	_refresh_deck_grid()
