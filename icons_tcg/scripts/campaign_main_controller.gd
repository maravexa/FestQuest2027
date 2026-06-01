## CampaignMainController — the Campaign menu, reached from the Icons & Minions splash.
## Shows a "CAMPAIGN" title with a "Bounty Board" subtitle, an identical ProfileBar top
## bar, and the five game modes (Common, Odd, Rare, Exotic, Tournament) presented as bounty
## posters hung side by side inside a dark-grey-bordered board. Each poster fills the board
## vertically and takes an equal 20% of its width, laid out top-to-bottom as: the mode name
## (underlined with a bottom-border rule), a LOCKED tag when locked, its reward list
## (doubloon payout + card-drop slot odds), and — only when locked — the unlock note.
##
## Rarity tiers are gated by the Campaign win track owned by StatsMgr: Common is always
## playable, while Odd/Rare/Exotic stay locked (keeping their themed border, but dimmed,
## with their win prerequisite shown along the bottom) until earned. Tournament is locked
## as "Under Development" until wired in. Hosted as a child of TCGMainController, which
## shows/hides its menu and listens for back_requested — it never frees itself or touches
## the parent layer directly.
class_name CampaignMainController
extends PanelContainer

signal back_requested
## Emitted when a playable tier is chosen. multiplier scales the doubloon reward
## for winning that tier's match. The host (TCGMainController) launches the battle.
signal tier_selected(tier_id: String, multiplier: float)

## Campaign tiers, left-to-right, each with its themed poster color and the
## doubloon-reward multiplier applied to a win. Tiers with multiplier <= 0 (Tournament)
## are stubs for now and are not yet wired to a match.
const TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32"), "multiplier": 0.5},  # bronze
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD"), "multiplier": 1.0},         # silver
	{"id": "rare", "label": "Rare", "color": Color("#E8B923"), "multiplier": 1.5},       # gold
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD"), "multiplier": 2.5},   # purple
	{"id": "tournament", "label": "Tournament", "color": Color("#C0392B"), "multiplier": 0.0},  # red (stub)
]

## Dark grey used for the bounty board's border.
const BOARD_BORDER_COLOR: Color = Color(0.35, 0.35, 0.4)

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

## Reward-rarity labels, indexed to match SlotMachineController.TIER_RARITY_WEIGHTS
## ([Common, Odd, Rare, Exotic] — the same order as the Rarity enum).
const RARITY_NAMES: Array[String] = ["Common", "Odd", "Rare", "Exotic"]

## Container holding one poster per tier — rebuilt whenever stats change so newly met
## unlock prerequisites flip a locked poster to playable without leaving the menu.
var _tiers_box: HBoxContainer = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	# Winning a Campaign match advances the unlock track; rebuild the posters so the
	# menu reflects it immediately, even while this screen is hidden behind a match.
	StatsMgr.stats_changed.connect(_populate_tiers)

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

	# Subtitle hung directly under the campaign title, naming the board below.
	var subtitle: Label = Label.new()
	subtitle.text = "Bounty Board"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 32)
	subtitle.add_theme_color_override("font_color", Color(0.82, 0.78, 0.55))
	column.add_child(subtitle)

	# The bounty board: a dark-grey-bordered panel framing the five posters. It expands
	# to take all the vertical room between the title and the back button.
	var board: PanelContainer = PanelContainer.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.add_theme_stylebox_override("panel", _make_board_style())
	column.add_child(board)

	var board_margin: MarginContainer = MarginContainer.new()
	board_margin.add_theme_constant_override("margin_left", 18)
	board_margin.add_theme_constant_override("margin_right", 18)
	board_margin.add_theme_constant_override("margin_top", 18)
	board_margin.add_theme_constant_override("margin_bottom", 18)
	board.add_child(board_margin)

	_tiers_box = HBoxContainer.new()
	_tiers_box.add_theme_constant_override("separation", 18)
	board_margin.add_child(_tiers_box)
	_populate_tiers()

	# Back button: bottom-right of the screen, outside the bounty board.
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	column.add_child(bottom_bar)

	var pusher: Control = Control.new()
	pusher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(pusher)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 220, 50)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	bottom_bar.add_child(back_btn)

	# Identical top bar (profile left, doubloons right) overlaid on top of the menu.
	add_child(ProfileBar.new())

## Dark-grey-bordered stylebox for the bounty board panel.
func _make_board_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.08)
	style.border_color = BOARD_BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	return style

## (Re)builds one poster per tier across the board. Common is always playable; the other
## rarity tiers are locked (dimmed, themed border kept) until their win prerequisite is
## met. Tournament is locked with an "Under Development" note until it is wired in.
func _populate_tiers() -> void:
	if _tiers_box == null:
		return
	for child: Node in _tiers_box.get_children():
		_tiers_box.remove_child(child)
		child.queue_free()

	for tier: Dictionary in TIERS:
		_tiers_box.add_child(_build_poster(tier))

## Builds a single bounty poster: a clickable rectangle that fills the board vertically
## and shares the width equally with its siblings (20% each). Content is stacked top
## (underlined mode name, then a LOCKED tag when locked), middle (rewards), bottom
## (unlock note when locked).
func _build_poster(tier: Dictionary) -> Button:
	var tier_id: String = tier["id"]
	var color: Color = tier["color"]
	var multiplier: float = tier["multiplier"]

	# Determine the poster's state up front so styling and content stay in sync.
	var is_tournament: bool = tier_id == "tournament"
	var unlocked: bool = (not is_tournament) and StatsMgr.is_tier_unlocked(tier_id)
	var bottom_note: String = ""
	if is_tournament:
		bottom_note = "Under Development"
	elif not unlocked:
		bottom_note = StatsMgr.get_unlock_requirement_text(tier_id)

	var poster: Button = Button.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(0, 300)
	poster.clip_text = true
	_style_poster(poster, color, unlocked)

	if unlocked:
		poster.pressed.connect(func() -> void: tier_selected.emit(tier_id, multiplier))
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
	name_label.add_theme_color_override("font_color", text_color)
	_ignore_mouse(name_label)
	title_box.add_child(name_label)

	# Directly under the title: a LOCKED tag. The slot is reserved on every poster (blank
	# when unlocked) so a locked poster's tag never shifts its rewards down relative to an
	# unlocked one — all posters keep an identical vertical layout.
	var locked_label: Label = Label.new()
	locked_label.text = "LOCKED" if not unlocked else ""
	locked_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	locked_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	locked_label.custom_minimum_size = Vector2(0, LOCKED_SLOT_HEIGHT)
	MenuStyle.autoscale_label(locked_label, 18, 10)
	locked_label.add_theme_color_override("font_color", Color(0.88, 0.45, 0.4))
	_ignore_mouse(locked_label)
	stack.add_child(locked_label)

	# Middle: the reward list, top-aligned in the remaining vertical space so its lines
	# stay aligned across posters (see _build_rewards).
	var rewards: Control = _build_rewards(tier_id, multiplier, text_color, is_tournament)
	rewards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(rewards)

	# Bottom: blank unless locked, in which case the unlock note lives here.
	var note_label: Label = Label.new()
	note_label.text = bottom_note
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.custom_minimum_size = Vector2(0, 88)
	note_label.add_theme_font_size_override("font_size", 22)
	note_label.add_theme_color_override("font_color", Color(0.82, 0.78, 0.55))
	_ignore_mouse(note_label)
	stack.add_child(note_label)

	return poster

## Builds the top-aligned reward block for a poster: the doubloon payout range for a win
## plus the post-win card-slot details (number of spins and per-rarity drop odds). Slot
## numbers are read straight from SlotMachineController so the advertised chances match
## what it actually rolls. Tournament has no wired rewards yet, so its block is a single
## "Rewards: TBD" line.
func _build_rewards(tier_id: String, multiplier: float, text_color: Color, is_tournament: bool) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	# Top-aligned, not centered: every poster reserves the same title band, LOCKED slot and
	# unlock-note slot, so the reward block starts at the same Y on each poster. Stacking
	# the lines from the top (rather than floating the block in the center of whatever space
	# is left) makes matching lines sit at the same height across posters — a clean grid —
	# instead of drifting with the line count.
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_theme_constant_override("separation", 4)
	_ignore_mouse(box)

	if is_tournament:
		box.add_child(_reward_line("Rewards: TBD", 48, text_color))
		return box

	# Doubloon payout range for a win: the HP-scaled base reward (15–50) times this
	# tier's multiplier.
	var lo: int = int(round(BASE_REWARD_MIN * multiplier))
	var hi: int = int(round(BASE_REWARD_MAX * multiplier))
	box.add_child(_reward_line("%d–%d doubloons" % [lo, hi], 57, text_color))

	# Post-win reward slots: how many reel spins this tier grants and the per-rarity
	# (already-percentage) odds of each spin's card drop. Only non-zero rarities listed.
	var rarity: int = _tier_rarity(tier_id)
	var dim: Color = text_color.darkened(0.15)
	var spins: int = int(SlotMachineController.TIER_SPINS.get(rarity, 1))
	box.add_child(_reward_line("%d card slot%s:" % [spins, "" if spins == 1 else "s"], 42, dim))

	var weights: Array = SlotMachineController.TIER_RARITY_WEIGHTS.get(rarity, [])
	for i: int in range(weights.size()):
		var weight: int = int(weights[i])
		if weight <= 0:
			continue
		# Percentage first, zero-padded to two digits, then the rarity name — so the numbers
		# line up in a fixed-width column instead of drifting with each name's length.
		box.add_child(_reward_line("%02d%% %s" % [weight, RARITY_NAMES[i]], 42, dim))

	return box

## Maps a campaign tier id to its Rarity enum value, matching the slot machine's
## tier-keyed reward tables (TIER_SPINS / TIER_RARITY_WEIGHTS).
func _tier_rarity(tier_id: String) -> int:
	match tier_id:
		"odd":
			return Constants.Rarity.ODD
		"rare":
			return Constants.Rarity.RARE
		"exotic":
			return Constants.Rarity.EXOTIC
		_:
			return Constants.Rarity.COMMON

## One left-aligned, mouse-transparent line of reward text. font_size is the cap the line
## scales up to; it shrinks to fit the poster width on narrow posters / low resolutions.
## The caps are scaled to 80% here (reward text reads 20% smaller than its callers request)
## so every reward line shrinks uniformly without touching each call site.
const REWARD_TEXT_SCALE: float = 0.8

func _reward_line(text: String, font_size: int, color: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var scaled_max: int = maxi(1, int(round(font_size * REWARD_TEXT_SCALE)))
	var scaled_min: int = maxi(1, int(round(10 * REWARD_TEXT_SCALE)))
	MenuStyle.autoscale_label(lbl, scaled_max, scaled_min)
	lbl.add_theme_color_override("font_color", color)
	_ignore_mouse(lbl)
	return lbl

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

## Makes a control (and, by convention, its overlay descendants) transparent to the
## mouse so clicks fall through to the poster button beneath.
func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
