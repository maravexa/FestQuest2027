## ProfileCreatorOverlay — the full-screen "name yourself and pick a starter deck" prompt that
## stands behind every route into a NEW profile.
##
## Two callers, one prompt:
##   ProfileBar        — the first run, when no profile exists yet. Not cancellable: the game has
##                       nothing to fall back to, so the only way out is to create one.
##   ProfileManagerScreen — "New Profile", adding an account beside the ones already saved. Here a
##                       Cancel button is offered, since backing out simply leaves the roster as is.
##
## Set `allow_cancel` before adding it to the tree. It emits exactly one of
## `created(username, starter_deck_path, start_tutorial)` / `canceled` and then leaves itself on
## screen — the host
## frees it, because only the host knows what should be showing afterwards.
##
## Creating the profile itself is the HOST's job (ProfileMgr.create_profile), not this overlay's.
##
## ── What the player is choosing ─────────────────────────────────────────────────────────────────
## Eighteen decks, not six: each guild offers its three PILLAR decks (Constants.MINION_PILLARS), and
## the build offered is the COMMON-tier one — ten copies of a single common body plus ten of a
## second, and RARE Icons only, no EXOTICs. That is deliberate teaching. A common-tier deck is very
## nearly a pure expression of one or two pillars, so a new player's first deck reads as ONE idea
## rather than a blend, and the same deck name reappears later at odd, rare and exotic tiers with
## more of the guild's toolkit folded in.
##
## The screen is a TRIPTYCH carousel: one faction per page, wrapping at both ends, with a 20/80 split
## between the pillar picker and the detail panel, and the chosen deck's cards laid out underneath.
class_name ProfileCreatorOverlay
extends Control

## The player answered both onboarding screens. Carries the trimmed username, starter deck, and
## whether the host should route the new profile directly into Icons 101.
signal created(username: String, starter_deck_path: String, start_tutorial: bool)
## The player backed out (only reachable while allow_cancel is true).
signal canceled

## Directory the starter decks are drawn from. The COMMON tier — see the class note above for why.
const STARTER_DECK_DIR: String = "res://shared/data/decks/common/"

## Three columns: pillar picker | deck detail | card preview.
##
## The picker is portrait art plus a name, so it needs little width. The detail column carries the
## blurb, both pillar readouts and the card grid. The preview column holds one card at a 5:7
## portrait aspect, which is a fixed shape rather than a share of the width — so it is given the
## smallest stretch and an AspectRatioContainer decides its real size from the height available.
const PICKER_RATIO: float = 0.20
const DETAIL_RATIO: float = 0.50
const PREVIEW_RATIO: float = 0.30

## Portrait card width-to-height ratio, matching CardPreviewController.
const CARD_ASPECT: float = 5.0 / 7.0

## The detail column reads at double the base size. It is the panel a new player spends the most
## time on — the blurb is the only prose on the screen that explains what a deck DOES — and the
## sizes it inherited from the old grid prompt were tuned for a caption, not for reading.
const DETAIL_TEXT_SCALE: float = 1.0

## The minion-pillar graph is scaled harder than the text. It is a SHAPE readout, and at base size
## its squares are 11px — legible, but not something a player reads the silhouette of across a
## 1920px screen. At 3x the bar is the widest mark in the column, which is what makes
## pillar-dominant vs blended a glance rather than a count.
const PILLAR_GRAPH_SCALE: float = 3.0

## The deck-stats strip renders at double its deck-builder size here, and its meters are doubled
## again inside DeckPillarStrip — the strip is a nine-cell readout crammed into a narrow builder
## column by origin, and this screen gives it a whole one.
const DECK_STATS_SCALE: float = 1.0

## Inset around the detail column's content, and the gap between its stacked blocks.
const DETAIL_PADDING: int = 18
const DETAIL_SEPARATION: int = 18

## Height of the translucent band the deck name sits in, at the bottom of each picker button.
const NAME_BAND_HEIGHT: float = 56.0

## Mini-preview tiles at the bottom of the detail column.
##
## Plain card ART, framed exactly the way the slot machine frames a reel card: the raw texture at
## STRETCH_KEEP_ASPECT_COVERED over a fallback-coloured backing, with no focal atlas.
##
## These were briefly real CardSlots so the row showed cards as they look in play. That was correct
## and unusably slow: a CardSlot is a full board widget (frame arc, content-scale sync, pip overlay)
## and a deck selection builds FORTY of them, which stalled the picker for about a second on every
## click. A TextureRect costs a texture reference. Nothing about a 100px tile could show the board
## detail that cost was buying.
const CARD_TILE_SIZE: Vector2 = Vector2(104, 148)
const LABEL_COLOR: Color = Color(0.70, 0.70, 0.80)
const BODY_COLOR: Color = Color(0.86, 0.86, 0.92)
const PRO_COLOR: Color = Color("#6FCF7F")
const CON_COLOR: Color = Color("#E08A6A")

## Whether a Cancel button is shown. False (the default) is the first-run case: there is no profile
## to return to, so the prompt cannot be dismissed.
var allow_cancel: bool = false
## Optional hosts reuse the starter browser for an existing profile.
var collect_username: bool = true
var confirm_text: String = "Start Playing"
var preview_factory: Callable
var deck_art_provider: Callable

## Heading and blurb. Overridable so "Welcome, Challenger" can become "New Profile" when this is
## opened from the Profile Manager rather than at first run.
var heading: String = "Welcome, Challenger"
var blurb: String = ("Create your profile. Your username saves your unlocked cards, "
	+ "custom decks, custom cards, and doubloons.")

var _name_edit: LineEdit = null
var _status: Label = null
var _confirm: Button = null
var _pending_username: String = ""
var _pending_starter_deck_path: String = ""
var _choosing_tutorial: bool = false

## Faction pages, in enum order, and where the carousel currently sits.
var _guilds: Array[int] = []
var _page: int = 0

## Deck file stems for the guild currently on screen, and which of them is selected.
var _page_decks: Array[String] = []
var _selected_stem: String = ""

## True when STARTER_DECK_DIR yielded nothing for ANY guild. That is a broken build, never a content
## state — but this prompt is MODAL and uncancellable on first run, so a scan that comes up empty
## must not be able to trap the player behind a confirm button that can never light up (which is
## exactly what shipped in 0.5.0). When set, the screen degrades to name-only: the profile is created
## with no starter deck and an empty collection, which is recoverable, rather than no profile at all.
var _no_starter_decks: bool = false

## Nodes rebuilt as the carousel turns.
var _faction_title: Label = null
var _faction_panel: PanelContainer = null
var _picker_column: VBoxContainer = null
var _detail_column: VBoxContainer = null
var _deck_buttons: Dictionary = {}   # stem -> Button

var _preview_column: VBoxContainer = null
var _preview_panel: CardDetailCreaturePanel = null
var _preview_aspect: AspectRatioContainer = null
var _preview_host: Control
var _stats_scroll: ScrollContainer = null
var _stats_column: VBoxContainer = null


## The first tile of the current grid (its rarest card, by the rarity-descending sort), used to seed
## the preview when a deck is selected.
var _first_card: CardDefinition = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

var _adaptive_split: HBoxContainer
var _adaptive_detail: ScrollContainer
var _adaptive_scroll: ScrollContainer
var _adaptive_margin: MarginContainer
var _pane_nav: HFlowContainer
var _selected_pane := 0
var _keyboard_height := -1.0

func _ready() -> void:
	_guilds = _s25_guilds()
	_no_starter_decks = ResourceLibrary.list_resource_paths(STARTER_DECK_DIR).is_empty()
	if _no_starter_decks:
		push_error("ProfileCreatorOverlay: no starter decks under %s — the profile will be created with an empty collection." % STARTER_DECK_DIR)
	_build_ui()
	_show_page(0)
	if _no_starter_decks:
		_status.text = "No starter decks found in this build — you'll begin with an empty collection."
	if collect_username:
		_name_edit.grab_focus()

## Escape cancels, but only when cancelling is allowed — at first run the key is swallowed so it
## cannot drop through to the menu underneath and leave the player looking at a profile-less game.
## Left/right turn the carousel, which is why they are consumed here rather than left to focus
## navigation: the pages ARE the primary choice on this screen.
func _unhandled_input(event: InputEvent) -> void:
	# The tutorial decision is a required second onboarding screen.  Swallow navigation that would
	# otherwise turn the now-hidden deck carousel or cancel a profile the player already confirmed.
	if _choosing_tutorial:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_left") \
				or event.is_action_pressed("ui_right"):
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_left"):
		get_viewport().set_input_as_handled()
		_show_page(_page - 1)
		return
	if event.is_action_pressed("ui_right"):
		get_viewport().set_input_as_handled()
		_show_page(_page + 1)
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if allow_cancel:
		canceled.emit()

# ---------------------------------------------------------------------------
# Shell
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	_adaptive_margin = margin
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 16)
	add_child(margin)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	# No screen heading and no blurb line. This screen is a browser — three columns of deck detail
	# and a card preview — and every row of chrome above them costs the art the height that makes a
	# deck legible. `heading` and `blurb` are still accepted so the two callers keep their API; they
	# simply have nowhere to render any more.

	# ── Carousel header: ◀  FACTION  ▶ ────────────────────────────────────────
	var carousel: HBoxContainer = HBoxContainer.new()
	carousel.add_theme_constant_override("separation", 8)
	carousel.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(carousel)

	carousel.add_child(_make_arrow("◀", -1))

	_faction_title = Label.new()
	_faction_title.add_theme_font_size_override("font_size", 24)
	_faction_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_faction_title.custom_minimum_size = Vector2(0, 56)
	_faction_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_faction_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	carousel.add_child(_faction_title)

	carousel.add_child(_make_arrow("▶", 1))

	# ── Faction page: 20% picker | 80% detail ─────────────────────────────────
	_pane_nav = HFlowContainer.new()
	content.add_child(_pane_nav)
	for entry in [["Decks",0],["Details",1],["Preview",2]]:
		var index: int = entry[1]
		_pane_nav.add_child(preload("res://shared/ui/design/kit.gd").tab(entry[0],func() -> void: _selected_pane = index; _fit_adaptive_starter()))
	_faction_panel = PanelContainer.new()
	_faction_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_faction_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_faction_panel)

	var split: HBoxContainer = HBoxContainer.new()
	_adaptive_split = split
	split.add_theme_constant_override("separation", 14)
	split.custom_minimum_size.x = 820
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var page_scroll := ScrollContainer.new()
	_adaptive_scroll = page_scroll
	page_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_faction_panel.add_child(page_scroll)
	page_scroll.add_child(split)

	_picker_column = VBoxContainer.new()
	_picker_column.add_theme_constant_override("separation", 10)
	_picker_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_column.size_flags_stretch_ratio = PICKER_RATIO
	split.add_child(_picker_column)

	# The detail column SCROLLS. At DETAIL_TEXT_SCALE 2x and PILLAR_GRAPH_SCALE 3x its content is
	# taller than the panel on a 1080p screen, and a Container that overflows does not clip politely
	# — it pushes its siblings out of the frame, which cost the card grid and the third picker
	# button. Scrolling keeps the requested sizes AND keeps everything reachable.
	var detail_scroll := ScrollContainer.new()
	_adaptive_detail = detail_scroll
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_stretch_ratio = DETAIL_RATIO
	split.add_child(detail_scroll)

	# A margin frame inside the scroll so the column's content is not flush against the panel border
	# and the scrollbar, and a generous separation so the six stacked blocks (title, stats, tagline,
	# pros/cons, pillars, cards) read as separate things rather than one wall.
	var detail_pad := MarginContainer.new()
	detail_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		detail_pad.add_theme_constant_override(side, DETAIL_PADDING)
	detail_scroll.add_child(detail_pad)

	_detail_column = VBoxContainer.new()
	_detail_column.add_theme_constant_override("separation", DETAIL_SEPARATION)
	_detail_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_pad.add_child(_detail_column)

	_preview_column = VBoxContainer.new()
	_preview_column.add_theme_constant_override("separation", 6)
	_preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_column.size_flags_stretch_ratio = PREVIEW_RATIO
	split.add_child(_preview_column)

	# No title or rarity line above the preview: the card face already prints its name, its rarity
	# edge, its guild and its type. A caption would repeat all four.

	# AspectRatioContainer rather than a fixed size: the card keeps its 5:7 shape at any window
	# height, which a stretch ratio alone cannot promise.
	_preview_aspect = AspectRatioContainer.new()
	var aspect := _preview_aspect
	aspect.ratio = CARD_ASPECT
	aspect.stretch_mode = AspectRatioContainer.STRETCH_FIT
	aspect.alignment_horizontal = AspectRatioContainer.ALIGNMENT_CENTER
	aspect.alignment_vertical = AspectRatioContainer.ALIGNMENT_BEGIN
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_column.add_child(aspect)

	_preview_panel = preview_factory.call() if preview_factory.is_valid() else CardDetailCreaturePanel.new()
	# A plain host prevents the card face's font/minimum-size changes from feeding
	# back into the aspect container at narrow portrait widths.
	_preview_host = Control.new()
	_preview_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aspect.add_child(_preview_host)
	_preview_host.add_child(_preview_panel)
	_preview_host.resized.connect(_layout_starter_preview)
	_layout_starter_preview.call_deferred()

	# The third column's second face, hidden until the deck-stats strip is clicked.
	_stats_scroll = ScrollContainer.new()
	_stats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_stats_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stats_scroll.visible = false
	_preview_column.add_child(_stats_scroll)

	_stats_column = VBoxContainer.new()
	_stats_column.add_theme_constant_override("separation", 8)
	_stats_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_scroll.add_child(_stats_column)

	# ── Actions ───────────────────────────────────────────────────────────────
	# One bottom bar: the username field on the left, the actions floated hard right. Both of the
	# screen's remaining inputs live on the same line, so nothing above the faction panel competes
	# with it for height.
	var action_row := HFlowContainer.new()
	action_row.add_theme_constant_override("separation", 16)
	content.add_child(action_row)
	content.move_child(action_row, 0)

	var name_label: Label = Label.new()
	name_label.text = "Username"
	name_label.visible = collect_username
	name_label.add_theme_font_size_override("font_size", 22)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_row.add_child(name_label)

	_name_edit = LineEdit.new()
	_name_edit.context_menu_enabled = false
	_name_edit.visible = collect_username
	_name_edit.placeholder_text = "Enter a username"
	_name_edit.max_length = 24
	_name_edit.add_theme_font_size_override("font_size", 22)
	_name_edit.custom_minimum_size = Vector2(200, 56)
	_name_edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_confirm())
	action_row.add_child(_name_edit)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", UITouch.font_px(17))
	_status.add_theme_color_override("font_color", Color("#CCAA33"))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_row.add_child(_status)

	if allow_cancel:
		var cancel: Button = Button.new()
		cancel.text = "Cancel"
		MenuStyle.style_menu_button(cancel, 18, 100, 56)
		MenuStyle.style_exit_button(cancel)
		cancel.pressed.connect(func() -> void: canceled.emit())
		action_row.add_child(cancel)

	_confirm = Button.new()
	_confirm.text = confirm_text
	_confirm.disabled = true
	_confirm.pressed.connect(_on_confirm)
	action_row.add_child(_confirm)
	_style_confirm(false)
	resized.connect(_fit_adaptive_starter)
	_fit_adaptive_starter.call_deferred()

func _make_arrow(glyph: String, step: int) -> Button:
	var btn: Button = Button.new()
	btn.text = glyph
	MenuStyle.style_menu_button(btn, 30, 64, 56)
	btn.pressed.connect(func() -> void: _show_page(_page + step))
	return btn

# ---------------------------------------------------------------------------
# Carousel
# ---------------------------------------------------------------------------

## Turns to a faction page. WRAPS at both ends — `posmod` rather than a clamp, so the six factions
## form a ring and neither arrow is ever a dead button.
##
## Changing page clears the deck selection: the confirm button must never stay lit pointing at a
## deck the player can no longer see.
func _show_page(index: int) -> void:
	_page = posmod(index, _guilds.size())
	var guild: int = _guilds[_page]
	_selected_stem = ""
	_deck_buttons.clear()

	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	_faction_title.text = "%s   (%d / %d)" % [
		Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"), _page + 1, _guilds.size()]
	_faction_title.add_theme_color_override("font_color", alt)
	MenuStyle.apply_popup_panel(_faction_panel, alt)

	_page_decks = _decks_for_guild(guild)
	_rebuild_picker(guild)
	# The first deck of every page is selected on arrival, so neither detail column is ever blank
	# and the player always has something to read rather than an instruction to click.
	if not _page_decks.is_empty():
		_select_deck(_page_decks[0])
	else:
		_clear(_detail_column)
	_refresh_confirm()

func _rebuild_picker(guild: int) -> void:
	_clear(_picker_column)
	var faces: Dictionary = _assign_face_icons(_page_decks)
	for stem: String in _page_decks:
		var deck: DeckDefinition = _load_deck(stem)
		if deck == null:
			continue
		var btn: Button = _make_deck_button(stem, deck, guild, faces.get(stem, null) as CardDefinition)
		_deck_buttons[stem] = btn
		_picker_column.add_child(btn)

## Picks ONE face Icon per deck on the page, all different.
##
## The decks of a guild SHARE Icons — Skydancer Ruby sits in two Bards lists, Flowdancer Alexis in
## two others — so taking each deck's first RARE Icon would put the same face on two buttons and
## make that pair indistinguishable at a glance, which is the whole job of the art here.
##
## Solved as a small assignment problem rather than greedily: a greedy pass can strand the last deck
## when an earlier one takes the only Icon it could have used. Three decks of three Icons is a
## trivial search space, so this tries combinations and takes the first with no repeats. If no
## perfect assignment exists (a guild whose decks genuinely share every Icon) it falls back to
## first-free-then-anything, so every button still shows a face.
func _assign_face_icons(stems: Array[String]) -> Dictionary:
	var options: Array[Array] = []
	for stem: String in stems:
		var deck: DeckDefinition = _load_deck(stem)
		options.append(_rare_icons(deck) if deck != null else [])

	var chosen: Array[CardDefinition] = []
	if _search_distinct(options, 0, [], chosen):
		var out: Dictionary = {}
		for i: int in range(stems.size()):
			if i < chosen.size():
				out[stems[i]] = chosen[i]
		return out

	var used: Dictionary = {}
	var fallback: Dictionary = {}
	for i: int in range(stems.size()):
		var pick: CardDefinition = null
		for def: CardDefinition in options[i]:
			if not used.has(def.id):
				pick = def
				break
		if pick == null and not options[i].is_empty():
			pick = options[i][0]
		if pick != null:
			used[pick.id] = true
			fallback[stems[i]] = pick
	return fallback

## Depth-first search for one Icon per deck with no id used twice. `taken` holds the ids already
## claimed further up the recursion.
func _search_distinct(options: Array[Array], index: int, taken: Array, out: Array[CardDefinition]) -> bool:
	if index >= options.size():
		return true
	for def: CardDefinition in options[index]:
		if taken.has(def.id):
			continue
		taken.append(def.id)
		out.append(def)
		if _search_distinct(options, index + 1, taken, out):
			return true
		taken.pop_back()
		out.pop_back()
	return false

## One pillar-deck button: a single RARE Icon's art, full-bleed, with the deck name floating over it.
##
## The art is the identification, not decoration — a new player has no idea what "Legion Bulwark" is,
## but they recognise faces, and that face is an Icon they will be playing. `face_def` comes from
## _assign_face_icons, so no two decks on a page wear the same one.
func _make_deck_button(stem: String, deck: DeckDefinition, guild: int, face_def: CardDefinition) -> Button:
	var btn: Button = Button.new()
	btn.custom_minimum_size.y = 96
	btn.toggle_mode = true
	btn.clip_contents = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The three buttons SHARE the column's height rather than sitting at their minimum with dead
	# space beneath — the picker is the primary control on this screen and should read as one.
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	btn.add_theme_stylebox_override("normal", _faction_stylebox(dark, alt))
	btn.add_theme_stylebox_override("hover", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))
	btn.add_theme_stylebox_override("pressed", _faction_stylebox(fill, Color.WHITE))
	btn.add_theme_stylebox_override("focus", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))

	# The art IS the button background: a single full-bleed TextureRect under everything, cropped to
	# fill rather than letterboxed (the same KEEP_ASPECT_COVERED the slot machine frames a reel card
	# with), so no guild colour shows through around it.
	var art := TextureRect.new()
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(art)

	# A dark band behind the name, bottom-anchored. The art underneath is arbitrary — some Icons are
	# painted on white sky — so the name needs its own ground rather than an outline alone.
	var band := ColorRect.new()
	band.color = Color(0, 0, 0, 0.62)
	band.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	band.anchor_top = 1.0
	band.offset_top = -NAME_BAND_HEIGHT
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(band)

	var name_label: Label = Label.new()
	name_label.text = _deck_display_name(deck, stem)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 20)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	name_label.add_theme_constant_override("outline_size", 2)
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.anchor_top = 1.0
	name_label.offset_top = -NAME_BAND_HEIGHT
	btn.add_child(name_label)

	var db: Node = get_node_or_null("/root/CardDatabase")
	if face_def != null:
		if deck_art_provider.is_valid():art.texture=deck_art_provider.call(face_def)
		elif db!=null:art.texture = db.get_card_texture(face_def.id)
		btn.tooltip_text = "%s — %s" % [_deck_display_name(deck, stem), face_def.card_name]

	btn.pressed.connect(func() -> void: _select_deck(stem))
	return btn

# ---------------------------------------------------------------------------
# Detail panel
# ---------------------------------------------------------------------------

func _select_deck(stem: String) -> void:
	_selected_stem = stem
	for key: String in _deck_buttons:
		(_deck_buttons[key] as Button).button_pressed = (key == stem)
	_rebuild_detail(stem)
	_refresh_confirm()

func _rebuild_detail(stem: String) -> void:
	_clear(_detail_column)
	var deck: DeckDefinition = _load_deck(stem)
	if deck == null:
		return
	var blurb_data: Dictionary = StarterDeckBlurbs.for_stem(stem)

	var name_label: Label = Label.new()
	name_label.text = _deck_display_name(deck, stem)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_font_size_override("font_size", int(26 * DETAIL_TEXT_SCALE))
	name_label.add_theme_color_override("font_color", Color.WHITE)
	_detail_column.add_child(name_label)

	# The deck-stats strip sits immediately under the title: it is the deck's numbers, and reading
	# them beside the name is how the three decks of a guild get compared. The prose follows.
	var strip := DeckPillarStrip.new()
	# ui_scale must be set BEFORE the strip enters the tree — its cells are built in _ready().
	strip.ui_scale = DECK_STATS_SCALE
	strip.tooltip_text = "Click for the full deck breakdown"
	strip.strip_clicked.connect(func() -> void: _show_deck_stats(deck))
	_detail_column.add_child(strip)
	strip.update_from_ids(deck.card_ids)

	var tagline: String = String(blurb_data.get("tagline", ""))
	if not tagline.is_empty():
		var tag: Label = Label.new()
		tag.text = tagline
		tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tag.add_theme_font_size_override("font_size", int(16 * DETAIL_TEXT_SCALE))
		tag.add_theme_color_override("font_color", LABEL_COLOR)
		_detail_column.add_child(tag)

	# Pro and con carry their colour on the TEXT, not just the glyph: the pair is the fastest read on
	# the panel and green/red says which is which before a word is parsed.
	_detail_column.add_child(_make_point("+", String(blurb_data.get("pro", "")), PRO_COLOR))
	_detail_column.add_child(_make_point("−", String(blurb_data.get("con", "")), CON_COLOR))

	# No separate pillar chart here any more — the deck-stats strip's third row carries the same
	# three pillars, on a faction plate, right under the title. Two readouts of one thing was one
	# too many, and the strip's version is the one that sits beside the numbers it belongs with.

	# The same DeckPillarStrip the deck builder pins under its deck list and the in-match player
	# popup shows: the balance pillars (ATK/SHD/SPD/HP/AURA, BURST/GUARD/TEMPO/SUSTAIN) plus the
	# ELEM cell's stacked element histogram. A starter deck is the first thing a new player reads
	# about this game, so it should teach the readout they will see everywhere else.
	var cards_label: Label = Label.new()
	cards_label.text = "Cards"
	cards_label.add_theme_font_size_override("font_size", int(16 * DETAIL_TEXT_SCALE))
	cards_label.add_theme_color_override("font_color", LABEL_COLOR)
	_detail_column.add_child(cards_label)
	_detail_column.add_child(_make_card_grid(deck))
	# Seed the preview with the deck's headline card — the first tile, which the rarity-descending
	# sort makes its rarest Icon — so the third column is populated the moment a deck is chosen.
	_preview_first_card(deck)

## Loads one card into the third column, and returns that column to CARD mode if the deck-stats
## breakdown was showing. Called by every card tile and once per deck selection.
func _show_card(def: CardDefinition) -> void:
	if _preview_panel == null or def == null:
		return
	_set_preview_mode(false)
	_preview_panel.apply_guild_style(def.faction)
	_preview_panel.update_card(TCGCardInstance.create_from_definition(def, true), false, null, true)

## Swaps the third column from the card preview to a verbose DECK STATS breakdown — the same numbers
## the strip carries, but named in full with their cohort ceilings and per-card pillar contents,
## which a nine-cell strip has no room to print. Clicking any card tile swaps back.
func _show_deck_stats(deck: DeckDefinition) -> void:
	if deck == null or _stats_column == null:
		return
	_set_preview_mode(true)
	_clear(_stats_column)

	var title := Label.new()
	title.text = "Deck Breakdown"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color.WHITE)
	_stats_column.add_child(title)

	var hint := Label.new()
	hint.text = "Click any card below to go back to the card view."
	UITextStandard.attach(hint, UITextStandard.Role.CAPTION,
		{"base_size": 13, "color": LABEL_COLOR})
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_column.add_child(hint)

	var analysis: Dictionary = TCGDeckMetrics.analyze_ids(deck.card_ids, CardDatabase)
	var values: Array[float] = TCGDeckMetrics.pillar_values(analysis)
	var ceilings: Array[float] = TCGDeckMetrics.reference_ceilings(CardDatabase)
	for i: int in range(TCGDeckMetrics.PILLARS.size()):
		var pillar: Dictionary = TCGDeckMetrics.PILLARS[i]
		var value: float = values[i] if i < values.size() else 0.0
		var cohort: float = ceilings[i] if i < ceilings.size() else 0.0
		_stats_column.add_child(_make_stat_line(
			String(pillar["name"]),
			"%s  (best Exotic: %s)" % [
				TCGDeckMetrics.format_pillar_value(pillar, value),
				TCGDeckMetrics.format_pillar_value(pillar, cohort)],
			pillar["color"] as Color))

	var elem_head := Label.new()
	elem_head.text = "Elements"
	elem_head.add_theme_font_size_override("font_size", UITouch.font_px(17))
	elem_head.add_theme_color_override("font_color", LABEL_COLOR)
	_stats_column.add_child(elem_head)
	for entry: Dictionary in TCGDeckMetrics.element_mix(analysis):
		# "label" is the element named in full (Fire, Hex, Physical); "code" is the two-letter form
		# the strip's slim bar uses. This panel has the width for the real name, which is the whole
		# reason it exists.
		_stats_column.add_child(_make_stat_line(
			"%s  (%d)" % [String(entry.get("label", "?")), int(entry.get("count", 0))],
			"%d%%" % int(round(100.0 * float(entry.get("share", 0.0)))),
			entry.get("color", Color.GRAY) as Color))

	var pillar_head := Label.new()
	pillar_head.text = "Minion pillars"
	pillar_head.add_theme_font_size_override("font_size", UITouch.font_px(17))
	pillar_head.add_theme_color_override("font_color", LABEL_COLOR)
	_stats_column.add_child(pillar_head)
	var bars := MinionPillarBars.new()
	bars.fixed_order = true
	_stats_column.add_child(bars)
	bars.update_from_ids(deck.card_ids, get_node_or_null("/root/CardDatabase"))

## One "label ......... value" line in the breakdown, with a colour chip carrying the pillar or
## element hue — the same channel the strip uses, so the two readouts agree at a glance.
func _make_stat_line(label_text: String, value_text: String, chip: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = chip
	style.set_corner_radius_all(2)
	dot.add_theme_stylebox_override("panel", style)
	row.add_child(dot)

	var name_label := Label.new()
	name_label.text = label_text
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(15))
	name_label.add_theme_color_override("font_color", BODY_COLOR)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var value_label := Label.new()
	value_label.text = value_text
	value_label.add_theme_font_size_override("font_size", UITouch.font_px(15))
	value_label.add_theme_color_override("font_color", Color.WHITE)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)
	return row

## Shows one of the third column's two faces. Both stay built; only visibility moves, so returning
## to the card view never rebuilds the card panel.
func _set_preview_mode(stats: bool) -> void:
	if _preview_aspect != null:
		_preview_aspect.visible = not stats
	if _stats_scroll != null:
		_stats_scroll.visible = stats

func _preview_first_card(deck: DeckDefinition) -> void:
	if _first_card != null:
		_show_card(_first_card)
		return
	# Fallback: the grid produced nothing (an empty or unresolvable deck). Nothing to show.

func _make_point(glyph: String, text: String, colour: Color) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var mark: Label = Label.new()
	mark.text = glyph
	mark.add_theme_font_size_override("font_size", int(18 * DETAIL_TEXT_SCALE))
	mark.add_theme_color_override("font_color", colour)
	mark.custom_minimum_size = Vector2(22 * DETAIL_TEXT_SCALE, 0)
	row.add_child(mark)

	var body: Label = Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", int(16 * DETAIL_TEXT_SCALE))
	body.add_theme_color_override("font_color", colour)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(body)
	return row

## Every card in the deck as an art tile, sorted RARITY DESCENDING then by name, with a copy count
## on any card appearing more than once. Scrolls, because a common-tier deck is ten-of-a-kind twice
## over and a fixed grid would either clip it or squeeze the panel above it.
func _make_card_grid(deck: DeckDefinition) -> Control:
	# NOT its own ScrollContainer any more: the whole detail column scrolls, and a scroll inside a
	# scroll traps the wheel over the grid and hides rows behind an inner viewport. The flow
	# container simply lays out to its full height and the outer scroll carries it.
	var grid: HFlowContainer = HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var db: Node = get_node_or_null("/root/CardDatabase")
	var counts: Dictionary = {}
	for cid: StringName in deck.card_ids:
		counts[cid] = int(counts.get(cid, 0)) + 1
	var entries: Array[Dictionary] = []
	for cid: Variant in counts:
		var def: CardDefinition = db.get_card(cid) if db != null else null
		if def == null:
			continue
		entries.append({"def": def, "count": int(counts[cid])})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: int = int((a["def"] as CardDefinition).rarity)
		var rb: int = int((b["def"] as CardDefinition).rarity)
		if ra != rb:
			return ra > rb
		return (a["def"] as CardDefinition).card_name < (b["def"] as CardDefinition).card_name)

	_first_card = null
	for entry: Dictionary in entries:
		var def: CardDefinition = entry["def"] as CardDefinition
		if _first_card == null:
			_first_card = def
		grid.add_child(_make_card_tile(def, int(entry["count"])))
	return grid

func _make_card_tile(def: CardDefinition, count: int) -> Control:
	# A Button rather than a PanelContainer: the tile drives the preview column, so it has to be
	# clickable AND keyboard-focusable, which a bare panel is neither.
	var holder: Button = Button.new()
	holder.custom_minimum_size = CARD_TILE_SIZE
	holder.clip_contents = true
	holder.tooltip_text = "%s  ·  %s" % [def.card_name, Constants.Rarity.keys()[def.rarity].capitalize()]
	holder.pressed.connect(func() -> void: _show_card(def))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.4)
	style.border_color = Constants.RARITY_COLORS.get(def.rarity, Color.GRAY)
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	for slot: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		holder.add_theme_stylebox_override(slot, style)

	# Guild-tinted backing, so a card whose art is missing still reads as a card rather than a hole.
	var backing := ColorRect.new()
	backing.color = Constants.GUILD_COLORS.get(def.faction, Color(0.13, 0.13, 0.2))
	backing.set_anchors_preset(Control.PRESET_FULL_RECT)
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(backing)

	var rect := TextureRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var db: Node = get_node_or_null("/root/CardDatabase")
	var tex: Texture2D = def.art_thumbnail if bool(def.get_meta("detached_preview", false)) else (db.get_card_texture(def.id) if db != null else null)
	rect.texture = tex
	rect.visible = tex != null
	holder.add_child(rect)

	if count > 1:
		var badge: Label = Label.new()
		badge.text = "x%d" % count
		badge.add_theme_font_size_override("font_size", UITouch.font_px(14))
		badge.add_theme_color_override("font_color", Color.WHITE)
		badge.add_theme_color_override("font_outline_color", Color.BLACK)
		badge.add_theme_constant_override("outline_size", 4)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		badge.set_anchors_preset(Control.PRESET_FULL_RECT)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(badge)
	return holder

# ---------------------------------------------------------------------------
# Data
# ---------------------------------------------------------------------------

## Confirm stays disabled until both answers are in — the button is the only affordance that says
## "a deck is still unpicked", so it must track every edit to either field.
func _refresh_confirm() -> void:
	var deck_answered: bool = not _selected_stem.is_empty() or _no_starter_decks
	var ready: bool = not _name_edit.text.strip_edges().is_empty() and deck_answered
	_confirm.disabled = not ready
	_style_confirm(ready)

## The confirm button carries its own readiness: grey while something is still unanswered, GREEN the
## moment both the name and a deck are in. Disabled state alone is too quiet a signal on a screen
## where the player's attention is in the middle column.
func _style_confirm(ready: bool) -> void:
	if _confirm == null:
		return
	# style_start_button is the project's existing green-primary treatment (it recolours border and
	# text over the shared menu-button shape), so this matches every other "go" button in the game
	# rather than inventing a second green.
	MenuStyle.style_menu_button(_confirm, 18, 140, 56)
	if ready:
		MenuStyle.style_start_button(_confirm)

func _on_confirm() -> void:
	var uname: String = _name_edit.text.strip_edges()
	if uname.is_empty():
		_status.text = "Enter a username first."
		return
	if _selected_stem.is_empty():
		if not _no_starter_decks:
			_status.text = "Pick a starting deck."
			return
		# Nothing to pick from — see _no_starter_decks. An empty path is a supported argument all the
		# way down (CardCollectionMgr.reset_for_new_profile skips the grant), so the profile is real.
		_show_tutorial_choice(uname, "")
		return
	_show_tutorial_choice(uname, "%s%s.tres" % [STARTER_DECK_DIR, _selected_stem])


## Second onboarding screen, reached only after name + starter deck have been committed.  The host
## creates the profile after either answer, and uses start_tutorial to decide whether Campaign opens
## directly on Icons 101 or returns to the ordinary menu.
func _show_tutorial_choice(username: String, starter_deck_path: String) -> void:
	_pending_username = username
	_pending_starter_deck_path = starter_deck_path
	_choosing_tutorial = true
	for child: Node in get_children():
		child.queue_free()

	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(720, 360)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 30)
	panel.add_child(column)

	var title := Label.new()
	title.text = "START WITH THE TUTORIAL?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITouch.font_px(34))
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	column.add_child(title)

	var explanation := Label.new()
	explanation.text = "Icons 101 teaches the game in five lessons, unlocked from left to right."
	explanation.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.add_theme_font_size_override("font_size", UITouch.font_px(20))
	explanation.add_theme_color_override("font_color", Color(0.88, 0.88, 0.92))
	column.add_child(explanation)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 20)
	column.add_child(buttons)

	var yes := Button.new()
	yes.text = "YES"
	MenuStyle.style_menu_button(yes, 26, 260, 62)
	MenuStyle.style_start_button(yes)
	yes.pressed.connect(func() -> void: _finish_creation(true))
	buttons.add_child(yes)

	var skip := Button.new()
	skip.text = "SKIP TUTORIAL"
	MenuStyle.style_menu_button(skip, 24, 260, 62)
	skip.pressed.connect(func() -> void: _finish_creation(false))
	buttons.add_child(skip)
	yes.grab_focus.call_deferred()


func _finish_creation(start_tutorial: bool) -> void:
	created.emit(_pending_username, _pending_starter_deck_path, start_tutorial)

## Returns the six S25 guilds, in enum order, for the faction carousel.
func _s25_guilds() -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GUILD_SEASON_MAP:
		if Constants.GUILD_SEASON_MAP[guild] == Constants.Season.S25:
			guilds.append(guild)
	return guilds

## The three pillar-deck file stems for a guild, by the `<guild_key>_<deck>` naming convention the
## common tier already uses. Read off disk rather than hardcoded, so adding a fourth deck to a guild
## needs no change here.
##
## Routed through ResourceLibrary, NOT a bare `.ends_with(".tres")` scan. An exported build ships
## text resources as `<name>.tres.remap` stubs, so the plain filter matched nothing in the packed
## game: every guild page came up with no decks, nothing was ever selected, and _refresh_confirm's
## "a deck is still unpicked" rule left Start Playing permanently disabled — a new player could not
## get off this screen at all. The helper normalises both forms (see shared/util/resource_library.gd,
## and the same fix already living in BracketSelector / CampaignMain / the deck-builder picker).
func _decks_for_guild(guild: int) -> Array[String]:
	var key: String = Constants.GuildFaction.keys()[guild].to_lower()
	var stems: Array[String] = []
	for path: String in ResourceLibrary.list_resource_paths(STARTER_DECK_DIR):
		var file: String = path.get_file()
		if file.begins_with(key + "_"):
			stems.append(file.trim_suffix(".tres"))
	stems.sort()
	return stems

func _load_deck(stem: String) -> DeckDefinition:
	return load("%s%s.tres" % [STARTER_DECK_DIR, stem]) as DeckDefinition

## The deck's RARE Icons, in list order. Common-tier decks carry RARE Icons only (no EXOTICs), which
## is what makes them legible as a starting point — so in practice this is every Icon in the deck.
func _rare_icons(deck: DeckDefinition) -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	var db: Node = get_node_or_null("/root/CardDatabase")
	if db == null:
		return out
	var seen: Dictionary = {}
	for cid: StringName in deck.card_ids:
		if seen.has(cid):
			continue
		var def: CardDefinition = db.get_card(cid)
		if def == null or def.card_class != Constants.CardClass.ICON:
			continue
		if def.rarity != Constants.Rarity.RARE:
			continue
		seen[cid] = true
		out.append(def)
	return out

## Strips the tier prefix a deck name carries internally ("COMMON - Legion Bulwark") so the player
## sees the deck, not the tier they happen to be starting at.
func _deck_display_name(deck: DeckDefinition, stem: String) -> String:
	var raw: String = deck.deck_name if deck != null else ""
	if raw.is_empty():
		return stem.capitalize()
	var parts: PackedStringArray = raw.split(" - ", false, 1)
	return parts[1] if parts.size() > 1 else raw

func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()

func _spacer() -> Control:
	var s: Control = Control.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

## A rounded faction-button stylebox: solid background, contrasting border.
func _faction_stylebox(bg: Color, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(8)
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	s.content_margin_left = 8
	s.content_margin_right = 8
	return s

func _layout_starter_preview() -> void:
	if not is_instance_valid(_preview_panel) or not is_instance_valid(_preview_host): return
	const DESIGN_SIZE := Vector2(600, 840)
	_preview_panel.size = DESIGN_SIZE
	_preview_panel.scale = Vector2.ONE * minf(_preview_host.size.x / DESIGN_SIZE.x, _preview_host.size.y / DESIGN_SIZE.y)

func _fit_adaptive_starter() -> void:
	if _adaptive_split == null: return
	var compact := minf(size.x,get_viewport_rect().size.x) < 840
	_adaptive_split.custom_minimum_size.x = 0 if compact else 820
	_adaptive_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pane_nav.visible = compact
	_picker_column.visible = not compact or _selected_pane == 0
	_adaptive_detail.visible = not compact or _selected_pane == 1
	_preview_column.visible = not compact or _selected_pane == 2
	_adaptive_margin.add_theme_constant_override("margin_bottom",16 + int(maxf(0,_keyboard_height)))
	for i in _pane_nav.get_child_count():
		_pane_nav.get_child(i).button_pressed = i == _selected_pane

func _process(_delta: float) -> void:
	var covered: float = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self)
	if not is_equal_approx(covered,_keyboard_height):
		_keyboard_height = covered
		_fit_adaptive_starter()
