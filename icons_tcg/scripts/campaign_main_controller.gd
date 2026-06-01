## CampaignMainController — the Campaign menu, reached from the Icons & Minions splash.
## Shows a "CAMPAIGN" title with a "Bounty Board" subtitle, an identical ProfileBar top
## bar, and the five game modes (Common, Odd, Rare, Exotic, Tournament) presented as bounty
## posters hung side by side inside a dark-grey-bordered board. Each poster fills the board
## vertically and takes an equal 20% of its width, laid out top-to-bottom as: the mode name
## (underlined with a bottom-border rule), a LOCKED tag when locked, its reward list
## (doubloon payout + card-drop slot odds), and — only when locked — the unlock note.
##
## All tiers are gated by the Campaign win track owned by StatsMgr: Common is always
## playable, while Odd/Rare/Exotic and Tournament stay locked (keeping their themed border,
## but dimmed, with their win prerequisite shown along the bottom) until earned —
## Tournament unlocking after 10 Exotic wins. Hosted as a child of TCGMainController, which
## shows/hides its menu and listens for back_requested — it never frees itself or touches
## the parent layer directly.
class_name CampaignMainController
extends PanelContainer

signal back_requested
## Emitted when a playable tier is chosen. multiplier scales the doubloon reward for winning
## that tier's match. opponent_deck is the AI deck rolled for that bounty here in the Campaign
## screen — the host (TCGMainController) inherits it rather than choosing its own, so the
## next-deck logic lives entirely on this screen. The host launches the battle.
signal tier_selected(tier_id: String, multiplier: float, opponent_deck: DeckDefinition)

## Campaign tiers, left-to-right, each with its themed poster color and the
## doubloon-reward multiplier applied to a win. Tournament is a clone of the Exotic
## match-up that pays triple Exotic's doubloons (2.5 × 3 = 7.5) and runs the richer
## Tournament reward reels; it unlocks after 10 Exotic wins (see StatsMgr.TIER_PREREQS).
const TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32"), "multiplier": 0.5},  # bronze
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD"), "multiplier": 1.0},         # silver
	{"id": "rare", "label": "Rare", "color": Color("#E8B923"), "multiplier": 1.5},       # gold
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD"), "multiplier": 2.5},   # purple
	{"id": "tournament", "label": "Tournament", "color": Color("#C0392B"), "multiplier": 7.5},  # red
]

## Dark grey used for the bounty board's border.
const BOARD_BORDER_COLOR: Color = Color(0.35, 0.35, 0.4)

## Red used for the Back button's text and border.
const BACK_BUTTON_COLOR: Color = Color("#C0392B")

## Muted gold shared by the subtitle line (its labels and the centre pipe).
const SUBTITLE_COLOR: Color = Color(0.82, 0.78, 0.55)

## The centre pipe between "Bounty Board" and the season label: a thick vertical rule.
const SUBTITLE_PIPE_WIDTH: int = 4
const SUBTITLE_PIPE_HEIGHT: float = 34.0

## Fixed width reserved at each end of the subtitle line for the Q/E paging hints. Keeping
## both ends the same width — whether or not a hint is shown — keeps the centre pipe dead-
## centre on every page.
const HINT_SLOT_WIDTH: float = 150.0

## The seasons the bounty board can show, paged left/right with Q/E like the CyberGIRL
## triptych. Only S25 is live; later seasons display their posters greyed-out as
## "Coming Soon". `available` gates whether the season's posters can be played.
const SEASONS: Array[Dictionary] = [
	{"label": "Season 25", "available": true},
	{"label": "Season 26", "available": false},
	{"label": "Season 27", "available": false},
]

## Horizontal travel of the slide-in when paging between seasons.
const SEASON_SLIDE_OFFSET: float = 80.0
const SEASON_SLIDE_DURATION: float = 0.18

## Upper cap for the poster title font. The mode name scales up to this to fill the
## poster width and shrinks below it on narrow posters / low resolutions (see
## MenuStyle.autoscale_label), rather than being a fixed size.
const TITLE_FONT_SIZE: int = 84

## Fixed vertical band the title occupies on every poster. Because the title font is
## autoscaled per-poster (a long word like "Tournament" shrinks more than "Odd"), the
## rendered title heights would otherwise differ and push each poster's rewards to a
## different Y. Reserving a constant band — taller than the largest title — and centering
## the text in it keeps the rewards below aligned row-to-row across all posters.
const TITLE_BAND_HEIGHT: int = 110

## Fixed vertical slot reserved for the LOCKED tag under the title. Reserved on every
## poster (blank when unlocked) so a locked poster's tag never shifts its rewards down
## relative to an unlocked poster's.
const LOCKED_SLOT_HEIGHT: int = 26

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

## "Thick" text-outline thicknesses for the poster title and the reward lines — doubled from
## their previous values (4/3 → 8/6 → here 16/12) so every bordered poster text reads with a
## much heavier black border.
const TITLE_OUTLINE_SIZE: int = 16
const REWARD_OUTLINE_SIZE: int = 12

## The deck-preview crop's faction-coloured border thickness and its caption band height.
const PREVIEW_BORDER_WIDTH: int = 6
const PREVIEW_CAPTION_HEIGHT: int = 28

## Pre-authored AI deck directory and the per-tier name tags used to pick a bounty's opponent
## deck. Common/Odd/Rare select decks whose name carries the matching tag; Exotic (and any
## untagged tier) selects the untagged decks. Owned here so the next-deck roll lives on the
## Campaign screen, not in the match controller.
const CAMPAIGN_AI_DECKS_DIR: String = "res://shared/data/decks/default_decks/"
const TIER_DECK_TAG: Dictionary = {"common": "COMMON", "odd": "ODD", "rare": "RARE"}

## The S25 poster row — rebuilt whenever stats change so newly met unlock prerequisites
## flip a locked poster to playable without leaving the menu. Later seasons are static
## "Coming Soon" rows and are not tracked here.
var _tiers_box: HBoxContainer = null

## The bounty roll: per-tier the AI deck the next match against that tier will use, plus the
## card_id whose art represents it on the poster. Rolled in _ready() and re-rolled by
## reroll_bounties() after every Campaign match, so each visit to the board shows a fresh
## line-up of opponents.
var _tier_decks: Dictionary = {}
var _tier_card_ids: Dictionary = {}

## The clip viewport that holds the season pages and crops the slide-in.
var _season_area: Control = null

## One page (subtitle line + bounty board) per entry in SEASONS, stacked in _season_area;
## only the active page is visible at a time.
var _season_pages: Array[Control] = []

## Index into SEASONS of the page currently shown.
var _active_season: int = 0

## True while a season slide tween is running, to swallow further Q/E until it settles.
var _season_sliding: bool = false

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	# Roll each bounty's opponent deck before building the posters so they can show the
	# matching deck-preview art.
	_roll_bounties()
	_build_ui()
	# Winning a Campaign match advances the unlock track (including the Tournament gate of
	# 10 Exotic wins); rebuild the posters so the menu reflects it immediately, even while
	# this screen is hidden behind a match.
	StatsMgr.stats_changed.connect(_populate_tiers)
	# Size the season pages to the viewport once it has a real size, and on every resize.
	_season_area.resized.connect(_layout_season_pages)
	_layout_season_pages.call_deferred()

## Pages the bounty board left (Q) / right (E) between seasons, mirroring the CyberGIRL
## triptych. Handled as unhandled input so menu buttons keep first dibs on the event.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cybergirl_tab_left"):
		_change_season(_active_season - 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_season(_active_season + 1)
		get_viewport().set_input_as_handled()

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

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "CAMPAIGN", 72)
	column.add_child(title)

	# Season pages live in a clipped viewport so a paged-in board slides in from the side
	# without spilling over the title or back button. It is a plain Control (not a
	# container) so each page can be positioned/sized manually for the slide.
	_season_area = Control.new()
	_season_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_season_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_season_area.clip_contents = true
	column.add_child(_season_area)

	# One page per season — its subtitle line (with Q/E hints) and its bounty board.
	for i: int in SEASONS.size():
		var page: Control = _build_season_page(i)
		page.visible = (i == _active_season)
		_season_area.add_child(page)
		_season_pages.append(page)

	# Back button: bottom-right of the screen, outside the bounty board. Red text + border.
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	column.add_child(bottom_bar)

	var pusher: Control = Control.new()
	pusher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(pusher)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 220, 50)
	_apply_back_button_red(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	bottom_bar.add_child(back_btn)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## Builds one full-viewport season page: a subtitle line (Q-left / E-right hints framing a
## "Bounty Board | Season NN" caption) above that season's bounty board. The board for an
## unavailable season is built once with greyed-out "Coming Soon" posters; the live S25
## board is tracked in _tiers_box so it can be rebuilt as tiers unlock.
func _build_season_page(index: int) -> Control:
	var info: Dictionary = SEASONS[index]
	var available: bool = info["available"]

	var page: VBoxContainer = VBoxContainer.new()
	# Name the container after its season (Season25 / Season26 / Season27) — the subtitle
	# line and bounty board for that season live together under it.
	page.name = "Season%s" % str(info["label"]).replace("Season ", "")
	page.add_theme_constant_override("separation", 20)
	page.add_child(_build_subtitle_line(info["label"], index))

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

	if available:
		# The live board: keep a handle so stats changes can rebuild it in place.
		_tiers_box = tiers_box
		_populate_tiers()
	else:
		_fill_tiers(tiers_box, false)

	return page

## Builds a season's subtitle line: a centred "Bounty Board | Season NN" caption framed by
## "◄ Q" / "E ►" paging hints at the far ends. The caption is split into three pieces —
## "Bounty Board" right-aligned, a centred vertical pipe, and the season left-aligned — so
## the pipe sits dead-centre on every page. Equal-width hint slots keep that centring whether
## or not a hint is shown (no left hint on the first season, no right hint on the last).
func _build_subtitle_line(season_label: String, index: int) -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)

	# Left end: pages back (Q), shown except on the first season.
	line.add_child(_make_hint_slot("◄ Q", index > 0, HORIZONTAL_ALIGNMENT_LEFT))

	# Centre group: the two labels expand equally on either side of the pipe, so the pipe
	# stays centred regardless of the differing "Bounty Board" / season label widths.
	var group: HBoxContainer = HBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_theme_constant_override("separation", 16)
	group.add_child(_make_subtitle_label("Bounty Board", HORIZONTAL_ALIGNMENT_RIGHT))
	group.add_child(_make_pipe())
	group.add_child(_make_subtitle_label(season_label, HORIZONTAL_ALIGNMENT_LEFT))
	line.add_child(group)

	# Right end: pages on (E), shown except on the last season.
	line.add_child(_make_hint_slot("E ►", index < SEASONS.size() - 1, HORIZONTAL_ALIGNMENT_RIGHT))

	return line

## One half of the subtitle caption: a gold label that expands to fill its side of the
## centre pipe, aligned toward the pipe (right for "Bounty Board", left for the season).
func _make_subtitle_label(text: String, align: HorizontalAlignment) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", SUBTITLE_COLOR)
	return label

## The centred divider between the two caption halves: a thick vertical gold rule.
func _make_pipe() -> Control:
	var pipe: Panel = Panel.new()
	pipe.custom_minimum_size = Vector2(SUBTITLE_PIPE_WIDTH, SUBTITLE_PIPE_HEIGHT)
	pipe.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pipe.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = SUBTITLE_COLOR
	style.set_corner_radius_all(2)
	pipe.add_theme_stylebox_override("panel", style)
	return pipe

## A fixed-width end slot holding a dim Q/E paging hint, aligned to its outer edge. The slot
## keeps its width even when the hint is hidden so the centre pipe stays centred.
func _make_hint_slot(hint_text: String, show_hint: bool, align: HorizontalAlignment) -> Control:
	var slot: Control = Control.new()
	slot.custom_minimum_size = Vector2(HINT_SLOT_WIDTH, 0)
	var hint: Label = _make_nav_hint(hint_text)
	hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = align
	hint.visible = show_hint
	slot.add_child(hint)
	return slot

## A small dim hint label for the Q/E season-paging affordance.
func _make_nav_hint(text: String) -> Label:
	var hint: Label = Label.new()
	hint.text = text
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", Color(0.55, 0.55, 0.62))
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return hint

## Stretches every season page to fill the clip viewport and parks the active page at the
## origin. Run after layout (deferred) and on every resize so the pages track the window.
func _layout_season_pages() -> void:
	if _season_area == null:
		return
	for page: Control in _season_pages:
		page.size = _season_area.size
	if _active_season >= 0 and _active_season < _season_pages.size():
		_season_pages[_active_season].position = Vector2.ZERO

## Pages to the season at `target`, clamped to the valid range (no wrap — like the
## triptych, the ends are dead stops). The incoming page slides in from the side of travel
## while the outgoing one slides out the opposite way.
func _change_season(target: int) -> void:
	if _season_sliding:
		return
	if target < 0 or target >= SEASONS.size() or target == _active_season:
		return

	var dir: float = 1.0 if target > _active_season else -1.0
	var outgoing: Control = _season_pages[_active_season]
	var incoming: Control = _season_pages[target]
	_active_season = target
	_season_sliding = true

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

## Styles the Back button with red text and a red border, keeping the shared menu-button
## shape/hover behaviour underneath.
func _apply_back_button_red(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		# Hover keeps the lighter-border treatment, derived from the red instead of grey.
		style.border_color = BACK_BUTTON_COLOR.lightened(0.25) if state == "hover" else BACK_BUTTON_COLOR
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", BACK_BUTTON_COLOR.lightened(0.2))
	button.add_theme_color_override("font_hover_color", BACK_BUTTON_COLOR.lightened(0.4))
	button.add_theme_color_override("font_pressed_color", BACK_BUTTON_COLOR)

## Dark-grey-bordered stylebox for the bounty board panel.
func _make_board_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.08)
	style.border_color = BOARD_BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	return style

## (Re)builds one poster per tier across the board. Common is always playable; every other
## tier (Odd/Rare/Exotic and Tournament) is locked (dimmed, themed border kept) until its
## win prerequisite is met.
func _populate_tiers() -> void:
	if _tiers_box == null:
		return
	_fill_tiers(_tiers_box, true)

## (Re)builds one poster per tier into the given row. `available` is the season's
## availability: the live S25 row (true) shows real lock/unlock state, while a future
## season's row (false) renders every poster greyed-out as "Coming Soon".
func _fill_tiers(box: HBoxContainer, available: bool) -> void:
	for child: Node in box.get_children():
		box.remove_child(child)
		child.queue_free()

	for tier: Dictionary in TIERS:
		box.add_child(_build_poster(tier, available))

## Builds a single bounty poster: a clickable rectangle that fills the board vertically
## and shares the width equally with its siblings (20% each). Content is stacked top
## (underlined mode name, then a LOCKED tag when locked), middle (rewards), bottom
## (unlock note when locked).
func _build_poster(tier: Dictionary, season_available: bool = true) -> Button:
	var tier_id: String = tier["id"]
	var color: Color = tier["color"]
	var multiplier: float = tier["multiplier"]

	# Determine the poster's state up front so styling and content stay in sync. Posters in
	# a not-yet-released season are uniformly greyed-out and never playable. Otherwise every
	# tier — Tournament included — is gated by its win prerequisite (Common is always open;
	# Tournament unlocks at 10 Exotic wins), with the requirement shown along the bottom
	# until met.
	var unlocked: bool = season_available and StatsMgr.is_tier_unlocked(tier_id)

	var bottom_note: String = ""
	if season_available and not unlocked:
		bottom_note = StatsMgr.get_unlock_requirement_text(tier_id)

	var poster: Button = Button.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(0, 300)
	poster.clip_text = true

	_style_poster(poster, color, unlocked)

	if unlocked:
		# Hand the pre-rolled opponent deck to the host so the match inherits this bounty's
		# chosen deck instead of rolling its own.
		var opponent_deck: DeckDefinition = _tier_decks.get(tier_id, null)
		poster.pressed.connect(func() -> void: tier_selected.emit(tier_id, multiplier, opponent_deck))
	else:
		poster.disabled = true
		poster.focus_mode = Control.FOCUS_NONE

	# The label content is drawn in an overlay that ignores the mouse so the whole
	# poster keeps acting as one button.
	var overlay: MarginContainer = MarginContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_theme_constant_override("margin_left", 14)
	overlay.add_theme_constant_override("margin_right", 14)
	overlay.add_theme_constant_override("margin_top", 16)
	overlay.add_theme_constant_override("margin_bottom", 16)
	_ignore_mouse(overlay)
	poster.add_child(overlay)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	_ignore_mouse(stack)
	overlay.add_child(stack)

	var text_color: Color = Color.WHITE if unlocked else Color(0.62, 0.62, 0.68)

	# Top: the mode name, wrapped in a panel that draws a bottom-border rule beneath it.
	var title_box: PanelContainer = PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", _title_underline_style(text_color))
	_ignore_mouse(title_box)
	stack.add_child(title_box)

	var name_label: Label = Label.new()
	name_label.text = tier["label"]
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# A fixed-height band so the title occupies the same vertical space on every poster
	# regardless of the autoscaled font size, keeping the rewards below aligned.
	name_label.custom_minimum_size = Vector2(0, TITLE_BAND_HEIGHT)
	# Fill the poster width up to the title cap, shrinking on narrow posters / low res.
	# No autowrap here: autoscale already shrinks the font to fit one line, and combining
	# autowrap with clip_text (set by autoscale) collapses a Label's min height to 1px,
	# which is what hid the title entirely.
	MenuStyle.autoscale_label(name_label, TITLE_FONT_SIZE, 14)
	# Title text in the tier's rarity colour with a thick black text border (doubled weight).
	name_label.add_theme_color_override("font_color", color)
	name_label.add_theme_constant_override("outline_size", TITLE_OUTLINE_SIZE)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_ignore_mouse(name_label)
	title_box.add_child(name_label)

	# Directly under the title: a status tag — "COMING SOON" for an unreleased season,
	# "LOCKED" for a gated tier, blank when playable. The slot is reserved on every poster
	# so the tag never shifts the rewards down relative to a poster without one.
	var tag_text: String = ""
	var tag_color: Color = Color(0.88, 0.45, 0.4)
	if not season_available:
		tag_text = "COMING SOON"
		tag_color = Color(0.7, 0.7, 0.75)
	elif not unlocked:
		tag_text = "LOCKED"
	var locked_label: Label = Label.new()
	locked_label.text = tag_text
	locked_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	locked_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	locked_label.custom_minimum_size = Vector2(0, LOCKED_SLOT_HEIGHT)
	MenuStyle.autoscale_label(locked_label, 18, 10)
	locked_label.add_theme_color_override("font_color", tag_color)
	_ignore_mouse(locked_label)
	stack.add_child(locked_label)

	# Middle: a square crop of the next AI deck's card art (framed in the card's faction
	# primary colour) expanding to fill the poster's centre, with the compressed reward lines
	# pinned below it. An unreleased season has no bounty to preview yet, so it gets an empty
	# expanding spacer in their place — keeping the reward row aligned across posters.
	if season_available:
		var preview: Control = _build_deck_preview(tier_id, text_color, unlocked)
		preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
		stack.add_child(preview)
		stack.add_child(_build_rewards(tier_id, multiplier, text_color))
	else:
		var spacer: Control = Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_ignore_mouse(spacer)
		stack.add_child(spacer)

	# Bottom: blank unless locked, in which case the win-prerequisite note lives here.
	var note_color: Color = SUBTITLE_COLOR
	var note_label: Label = Label.new()
	note_label.text = bottom_note
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.custom_minimum_size = Vector2(0, 88)
	note_label.add_theme_font_size_override("font_size", 22)
	note_label.add_theme_color_override("font_color", note_color)
	_ignore_mouse(note_label)
	stack.add_child(note_label)

	return poster

## Builds the compressed two-line reward block for a poster: the doubloon payout range for a
## win, then the post-win card-slot line (number of spins plus the per-rarity drop odds, each
## percentage tinted its rarity colour). Slot numbers are read straight from
## SlotMachineController so the advertised chances match what it actually rolls — Tournament
## included.
func _build_rewards(tier_id: String, multiplier: float, text_color: Color) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_theme_constant_override("separation", 4)
	_ignore_mouse(box)

	# Line 1 — doubloon payout range for a win: the HP-scaled base reward (15–50) times this
	# tier's multiplier as "+lo - +hi", followed by the coin.
	var lo: int = int(round(BASE_REWARD_MIN * multiplier))
	var hi: int = int(round(BASE_REWARD_MAX * multiplier))
	box.add_child(_doubloon_reward_line(lo, hi, 57))

	# Line 2 — spins + per-rarity drop odds, collapsed onto one line.
	box.add_child(_spins_reward_line(tier_id, text_color))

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
## a RichTextLabel autoscaled on its tag-free text to fit narrow posters.
func _spins_reward_line(tier_id: String, text_color: Color) -> Control:
	var rarity: int = _tier_rarity(tier_id)
	var spins: int = int(SlotMachineController.TIER_SPINS.get(rarity, 1))
	var weights: Array = SlotMachineController.TIER_RARITY_WEIGHTS.get(rarity, [])
	var dim_hex: String = text_color.darkened(0.15).to_html(false)

	# Build the per-rarity percentage segments and a tag-free copy for width measurement.
	var parts: Array[String] = []
	var plain_parts: Array[String] = []
	for i: int in range(weights.size()):
		var weight: int = int(weights[i])
		if weight <= 0:
			continue
		parts.append("[color=#%s]%02d%%[/color]" % [RARITY_COLORS[i].to_html(false), weight])
		plain_parts.append("%02d%%" % weight)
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

	var plain: String = "Spins: %d  [%s]" % [spins, ", ".join(plain_parts)]
	var scaled_max: int = maxi(1, int(round(42 * REWARD_TEXT_SCALE)))
	var scaled_min: int = maxi(1, int(round(10 * REWARD_TEXT_SCALE)))
	MenuStyle.autoscale_richtext(rich, plain, scaled_max, scaled_min)
	return rich

## The doubloon payout reward line: the "+lo - +hi" range followed by a gold coin icon. The
## amounts are gold with a thick black text border; the "-" separator is white. A plain Label
## can't mix colours per-segment, so this is a RichTextLabel driven by BBCode, autoscaled on
## its tag-free text so it shrinks to fit narrow posters. The coin trails the numbers so it
## reads as the unit that follows the amount.
func _doubloon_reward_line(lo: int, hi: int, font_size: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_ignore_mouse(row)

	var gold_hex: String = MenuStyle.COIN_GOLD.to_html(false)
	var amount_open: String = "[outline_size=%d][outline_color=#000000][color=#%s]" % [REWARD_OUTLINE_SIZE, gold_hex]
	var amount_close: String = "[/color][/outline_color][/outline_size]"

	var rich: RichTextLabel = RichTextLabel.new()
	rich.bbcode_enabled = true
	rich.fit_content = true
	rich.scroll_active = false
	rich.autowrap_mode = TextServer.AUTOWRAP_OFF
	rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rich.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rich.text = "%s+%d%s [color=#FFFFFF]-[/color] %s+%d%s" % [
		amount_open, lo, amount_close, amount_open, hi, amount_close]
	_ignore_mouse(rich)

	var scaled_max: int = maxi(1, int(round(font_size * REWARD_TEXT_SCALE)))
	var scaled_min: int = maxi(1, int(round(10 * REWARD_TEXT_SCALE)))
	MenuStyle.autoscale_richtext(rich, "+%d - +%d" % [lo, hi], scaled_max, scaled_min)
	row.add_child(rich)
	row.add_child(MenuStyle.make_coin(30))
	return row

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

		var focus: StyleBoxFlat = _poster_style(color.darkened(0.7), color.lightened(0.2))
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

## Builds the poster's centre deck preview: a square, centre-cropped piece of the next AI
## deck's card art, framed in that card's faction primary colour with a thick border, captioned
## beneath with the card's name. Mirrors the in-match AI card flash. Locked tiers show the same
## preview dimmed (the matchup still exists, it just isn't playable yet).
func _build_deck_preview(tier_id: String, text_color: Color, unlocked: bool) -> Control:
	var card_id: StringName = _tier_card_ids.get(tier_id, &"")
	var card: CardDefinition = CardDatabase.get_card(card_id) if card_id != &"" else null
	var faction: Constants.GuildFaction = card.faction if card != null else Constants.GuildFaction.IMPERIAL_LEGION
	var border_color: Color = Constants.GUILD_FILL_COLORS.get(faction, Color.WHITE)

	var block: VBoxContainer = VBoxContainer.new()
	block.add_theme_constant_override("separation", 6)
	_ignore_mouse(block)

	# Square crop, centered, expanding to fill the space between the title and the rewards.
	var frame: AspectRatioContainer = AspectRatioContainer.new()
	frame.ratio = 1.0
	frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	frame.size_flags_horizontal = Control.SIZE_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not unlocked:
		frame.modulate = Color(1, 1, 1, 0.4)
	_ignore_mouse(frame)
	block.add_child(frame)

	var border: PanelContainer = PanelContainer.new()
	border.clip_contents = true
	var bs: StyleBoxFlat = StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0)
	bs.border_color = border_color
	bs.set_border_width_all(PREVIEW_BORDER_WIDTH)
	bs.set_corner_radius_all(6)
	border.add_theme_stylebox_override("panel", bs)
	_ignore_mouse(border)
	frame.add_child(border)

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

	# Caption: the name of the card whose art is shown.
	var caption: Label = Label.new()
	caption.text = card.card_name if card != null else ""
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.custom_minimum_size = Vector2(0, PREVIEW_CAPTION_HEIGHT)
	MenuStyle.autoscale_label(caption, 22, 10)
	caption.add_theme_color_override("font_color", text_color)
	caption.add_theme_constant_override("outline_size", 4)
	caption.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_ignore_mouse(caption)
	block.add_child(caption)
	return block

# ---------------------------------------------------------------------------
# Bounty roll — the next-deck logic, owned here on the Campaign screen
# ---------------------------------------------------------------------------

## Re-rolls every bounty's opponent deck and rebuilds the live poster row. Called by the host
## (TCGMainController) after each Campaign match so returning to the board shows a fresh
## line-up of opponents.
func reroll_bounties() -> void:
	_roll_bounties()
	_populate_tiers()

## Picks, for every tier, the AI deck its next match will use plus a representative card whose
## art previews it. Loads the deck pool once and shares it across tiers.
func _roll_bounties() -> void:
	var all_decks: Array[DeckDefinition] = _load_campaign_ai_decks()
	for tier: Dictionary in TIERS:
		var tier_id: String = tier["id"]
		var deck: DeckDefinition = _pick_opponent_deck(tier_id, all_decks)
		_tier_decks[tier_id] = deck
		_tier_card_ids[tier_id] = _pick_representative_card(deck)

## Picks a random AI deck for the given tier from the supplied pool. Common/Odd/Rare select
## decks whose deck_name carries the matching tag; Exotic (and any unmapped tier) selects the
## untagged decks. Returns null when no decks exist at all.
func _pick_opponent_deck(tier_id: String, all_decks: Array[DeckDefinition]) -> DeckDefinition:
	if all_decks.is_empty():
		return null
	var pool: Array[DeckDefinition] = []
	if TIER_DECK_TAG.has(tier_id):
		var tag: String = TIER_DECK_TAG[tier_id]
		for deck: DeckDefinition in all_decks:
			if deck.deck_name.begins_with(tag):
				pool.append(deck)
	else:
		# Exotic / fallback: the untagged decks only (the original Exotic playlist).
		for deck: DeckDefinition in all_decks:
			if not _is_tier_tagged(deck.deck_name):
				pool.append(deck)
	if pool.is_empty():
		push_warning("CampaignMain: no decks for tier '%s'; using full pool" % tier_id)
		pool = all_decks
	return pool[randi() % pool.size()]

## Loads every DeckDefinition .tres from the Campaign AI decks directory.
func _load_campaign_ai_decks() -> Array[DeckDefinition]:
	var decks: Array[DeckDefinition] = []
	var dir: DirAccess = DirAccess.open(CAMPAIGN_AI_DECKS_DIR)
	if dir == null:
		push_warning("CampaignMain: cannot open '%s'" % CAMPAIGN_AI_DECKS_DIR)
		return decks
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if fname.ends_with(".tres") and not dir.current_is_dir():
			var deck: DeckDefinition = load(CAMPAIGN_AI_DECKS_DIR + fname) as DeckDefinition
			if deck != null:
				decks.append(deck)
		fname = dir.get_next()
	dir.list_dir_end()
	return decks

## True when a deck name carries a Campaign tier tag (COMMON/ODD/RARE), i.e. it belongs to a
## rarity tier rather than the untagged Exotic playlist.
func _is_tier_tagged(deck_name: String) -> bool:
	for tag: String in TIER_DECK_TAG.values():
		if deck_name.begins_with(tag):
			return true
	return false

## Picks a random card from a deck to represent it on the poster. Returns &"" for an empty or
## null deck; the preview then falls back to a guild-colored square with no caption.
func _pick_representative_card(deck: DeckDefinition) -> StringName:
	if deck == null or deck.card_ids.is_empty():
		return &""
	return deck.card_ids[randi() % deck.card_ids.size()]

## Makes a control (and, by convention, its overlay descendants) transparent to the
## mouse so clicks fall through to the poster button beneath.
func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
