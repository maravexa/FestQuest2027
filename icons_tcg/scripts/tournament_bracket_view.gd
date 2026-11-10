## TournamentBracketView — a reusable, drawn DOUBLE-ELIMINATION bracket screen.
##
## Renders a TournamentRun as a classic bracket: profile-picture entrant slots at each match
## node, connected by lines that route winners across the Winners tree and losers through the
## Losers tree into a single Grand Final. The player's next match is highlighted. The host plays
## that match and calls setup() again to refresh the board.
##
## TABS. The two halves of the bracket are SEPARATE PAGES — WINNERS on the left tab, LOSERS on the
## right — switched with the project-standard Q / E carousel actions (`cybergirl_tab_left` /
## `cybergirl_tab_right`) or by clicking a tab name. This is not only organisation: the whole canvas
## is uniformly scaled to fit the view, so drawing both regions at once forced the scale down until
## the portraits rendered at ~55px on a 1080p screen. One region per page roughly halves the natural
## height and doubles the fit scale, which is what buys the bigger pictures. The Grand Final appears
## on BOTH pages — it is the terminus of each tree — and its connector is drawn only from the feeder
## that lives on the page you are looking at.
##
## The LOSERS page is drawn MIRRORED: its rounds run right-to-left so its Grand Final lands on the
## LEFT edge of the screen, against the Winners page's on the right. Paged back and forth, the two
## halves close toward each other the way a printed double-elimination bracket does, instead of both
## marching the same way and reading as two unrelated trees.
##
## The active page is auto-selected from the player's current bracket on every setup(), so the board
## always opens on the half the player is actually in.
##
## The whole bracket is laid out at a natural size, then uniformly scaled to FILL the available
## screen (centred), so it grows with the window instead of sitting cramped in a scroll box — the
## profile pictures and labels scale up with it. The rows fix the natural HEIGHT, but the natural
## WIDTH is solved per page from the view's aspect (see _column_pitch_for_tab): a shallow page like
## WINNERS spreads its columns apart to claim the full width rather than fitting to its height and
## leaving both sides empty.
##
## Results are revealed PROGRESSIVELY: a non-player (AI-vs-AI) match only shows its winner/loser
## once the player has reached a later round, so the bracket isn't spoiled to the final standings
## the moment it opens. Earlier rounds fill in as the player advances.
##
## Reuse contract (Campaign and LAN): pure component — it never references its
## host. It exposes two signals and is driven entirely through setup(run):
##   - next_match_requested — the player pressed "Next Match" (host launches the next battle).
##   - back_requested        — the player pressed Back/Done (host leaves the tournament). While the
##     non-resumable run is still live this confirms abandonment. Durable hosts opt into resumable Back.
class_name TournamentBracketView
extends Control

signal next_match_requested
signal back_requested

## The two bracket pages. WINNERS is the left tab, LOSERS the right.
const TAB_WINNERS: int = 0
const TAB_LOSERS: int = 1
const TAB_NAMES: Array[String] = ["WINNERS", "LOSERS"]

## Node geometry, in NATURAL units — the whole canvas is uniformly scaled to fit the view, so what
## these control is each element's share of the node, not its size on screen. That inversion is the
## thing to keep in mind when tuning: growing PROFILE_PX also grows the canvas, which shrinks the
## fit scale, so a bigger picture ON SCREEN needs PROFILE_PX to grow FASTER than NODE_H does. The
## same in reverse for text — the fonts below are LARGER than the old ones precisely so the labels
## render SMALLER once the (much taller) canvas is scaled down to fit.
##
## A match node is laid out HORIZONTALLY: the round label across the top, then the two entrants
## side by side separated by a "vs", each entrant being a portrait with its deck name underneath.
## PROFILE_PX is the portrait's HEIGHT; SLOT_W is its width (card art is landscape, so the slot is
## a little wider than it is tall and the art is centre-cropped to fill it).
const SLOT_W: float = 210.0
const PROFILE_PX: float = 200.0
const NAME_H: float = 46.0
## Gap between the portrait and the deck name inside a slot. Counted into SLOT_H so the constant
## matches what the slot's box actually lays out.
const SLOT_GAP: float = 8.0
## Thickness of the win/loss frame around a slot. The frame is the slot box's own border and is
## ALWAYS reserved (transparent until the match settles), so a result never shifts the layout.
const RESULT_FRAME_WIDTH: int = 8
## The slot's inner column — the outer footprint minus the frame it always reserves.
const SLOT_INNER_W: float = SLOT_W - float(RESULT_FRAME_WIDTH) * 2.0
const SLOT_H: float = PROFILE_PX + SLOT_GAP + NAME_H + float(RESULT_FRAME_WIDTH) * 2.0
## The divider column between the two entrants — the "vs" label's band, and so also the horizontal
## breathing room between the pair of portraits.
const VS_W: float = 56.0
## Inner padding between the panel's edge and its contents — matches the stylebox content margin.
## This is the node's own frame of empty space, and the main dial for how uncluttered a match reads.
const NODE_PAD: float = 18.0
## Height of the round-label band. Sized to hold the (now doubled) round text — the label's font is
## clamped to fit inside it, so this constant is what actually caps how big the round text can get.
const HEADER_H: float = 60.0
## Gap between the round label and the entrant row beneath it. Counted into NODE_H so the constant
## matches what the panel's VBox actually lays out.
const HEADER_GAP: float = 10.0
const NODE_W: float = SLOT_W * 2.0 + VS_W + NODE_PAD * 2.0
const NODE_H: float = HEADER_H + HEADER_GAP + SLOT_H + NODE_PAD * 2.0
## Bounds on the empty GUTTER between one column's right edge and the next column's left edge. The
## actual gutter is solved per page against the view's aspect (see _column_pitch_for_tab) so the
## bracket claims the screen's width instead of fitting to its height and leaving the sides empty.
## The minimum is the old fixed spacing; the maximum stops a shallow tree from stretching into long
## empty horizontal runs.
const MIN_COL_GAP: float = 90.0
const MAX_COL_GAP: float = 460.0
const MARGIN_X: float = 16.0
const WIN_TOP: float = 8.0
## Vertical pitch of one bracket row. Must be >= NODE_H or rows overlap; the surplus is the gap.
## The surplus also absorbs a node that outgrows NODE_H because a long deck name wrapped to two
## lines, so keep it comfortably above zero.
const WIN_STEP: float = NODE_H + 56.0
## Connector thickness, in natural units.
const LINE_WIDTH: float = 4.0
## Where in the gutter between two columns a connector's vertical leg runs, as a fraction of the way
## from the destination node's facing edge toward the feeder's. Both feeders of a node share it: that
## shared vertical IS the bracket's junction bar.
const CHANNEL_FRAC: float = 0.5

## Slot/header label font sizes, in the same natural units as the geometry above. These are only the
## values a node is BUILT with; _apply_label_scale rewrites them once the fit scale is known.
const HEADER_FONT: int = 26
const NAME_FONT: int = 28

## Target ON-SCREEN size of the node labels, in real pixels. The labels live inside the uniformly
## scaled canvas, so their natural font size is derived as `target / scale` — which keeps them
## legible at the same size whether the bracket holds 8 entrants or 32, instead of shrinking with
## the tree until a 16-entrant LAN bracket renders its names at 7px.
##
## The portraits deliberately do NOT get this treatment: they are sized in natural units and so DO
## shrink with a bigger bracket, which is what makes a small bracket read as mostly-faces.
const NAME_PX_ON_SCREEN: float = 15.0
const HEADER_PX_ON_SCREEN: float = 26.0
## Bounds on the derived natural font size, so an extreme scale can't produce a degenerate value.
## The derived size is ALSO capped against the band it sits in (see _apply_label_scale): a font
## taller than its band grows the label's minimum size, which would push the node past NODE_W /
## NODE_H — the constants every position and connector is computed from.
const MIN_LABEL_FONT: int = 6
const MAX_LABEL_FONT: int = 200

## Largest uniform scale the fill applies, so a small bracket on a huge monitor doesn't blow up
## into a handful of enormous cards.
const MAX_FIT_SCALE: float = 3.0

## Progressive-reveal modes for a match node.
const REVEAL_HIDDEN: int = 0    # a future round — TBD vs TBD, no result
const REVEAL_MATCHUP: int = 1   # current round — show the pairing, but not who won
const REVEAL_FULL: int = 2      # a past round — show the pairing AND the winner/loser
## Sentinel "reveal everything" threshold used once the player is finished (final standings).
const REVEAL_ALL: int = 1 << 30

const COLOR_WIN: Color = Color("#C9A24B")   # Winners-bracket lines / accents
const COLOR_LOS: Color = Color("#7E8A9A")   # Losers-bracket lines / accents
const COLOR_GF: Color = Color("#E8E8E8")    # Grand-final lines
const COLOR_PLAYER: Color = Color("#FFD24A")
const COLOR_WINNER: Color = Color("#5BD46A") # settled winner — green
const COLOR_LOSER: Color = Color("#E5484D")  # settled loser — red
const COLOR_TBD: Color = Color(0.55, 0.55, 0.6)
const COLOR_TAB_IDLE: Color = Color(0.6, 0.6, 0.68)

## Page cross-slide, matching the Q/E paging on the Player Profile and Campaign screens.
const TAB_SLIDE_OFFSET: float = 80.0
const TAB_SLIDE_DURATION: float = 0.18

## The footer's "Next Match" button — the run's single forward action, so it is the brightest thing
## on the screen and sits centred beneath the bracket.
const NEXT_GREEN: Color = Color("#2FBF4F")
const NEXT_GREEN_HOVER: Color = Color("#46D967")
const NEXT_GREEN_PRESSED: Color = Color("#1E8F39")
const NEXT_BUTTON_W: float = 280.0
const NEXT_BUTTON_H: float = 56.0

var run: TournamentRun = null

## When true the Next / Back controls are hidden — used by multiplayer contestants and spectators,
## who follow the leader's authoritative bracket and cannot advance it themselves. Q/E paging stays
## live for them: looking around the bracket isn't driving it.
var read_only: bool = false
## Local durable runs can leave the view without abandoning their progress.
var resumable := false
var top_inset := 0.0

var _built: bool = false
var _view_area: Control = null
var _status_label: Label = null
var _next_btn: Button = null
var _back_btn: Button = null
var _tab_buttons: Array[Button] = []
var _exit_confirm: StyledConfirmDialog = null

## Per-page state, indexed by TAB_*. Each page owns its own canvas, its own natural size + match
## positions, and its own label registries (the two pages fit at DIFFERENT scales, so their label
## font sizes are derived independently).
##   { page: Control, canvas: TournamentBracketCanvas, natural: Vector2, nodes: Dictionary,
##     pos: Dictionary, names: Array[Label], headers: Array[Label] }
var _tabs: Array[Dictionary] = []

var _active_tab: int = TAB_WINNERS
var _tab_sliding: bool = false

## Builds the static chrome once, then (re)populates the bracket for the current run. Safe to
## call repeatedly — each call rebuilds the node panels and connector lines from `run`.
func setup(p_run: TournamentRun) -> void:
	run = p_run
	if not _built:
		_build_chrome()
		_built = true
	_rebuild_bracket()

# ---------------------------------------------------------------------------
# Chrome
# ---------------------------------------------------------------------------

func _build_chrome() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color.BLACK
	add_child(bg)

	var root: VBoxContainer = VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	root.offset_left = 16
	root.offset_top = top_inset + 12
	root.offset_right = -16
	root.offset_bottom = -12
	add_child(root)

	# Title row: the heading on the left, the leave action pinned to the far right. Exit sits up here
	# rather than beside Next Match so the two can never be mis-clicked for each other — the action
	# that advances the run and the action that abandons it are at opposite corners.
	var title_row: HBoxContainer = HBoxContainer.new()
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_theme_constant_override("separation", 16)
	root.add_child(title_row)

	var title: Label = Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.text = "TOURNAMENT"
	title.tooltip_text = "Winners and Losers brackets feed one final. The final's loser is eliminated, even without an earlier loss."
	# The chrome sits OUTSIDE the scaled canvas, so these are literal on-screen pixels — unlike the
	# node fonts, which are in the canvas's natural units.
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color.WHITE)
	title_row.add_child(title)
	UITextStandard.attach(title,UITextStandard.Role.TITLE,{"base_size":32,"keep_color":true})

	_back_btn = Button.new()
	_back_btn.text = "Exit to Campaign"
	_back_btn.custom_minimum_size = Vector2(200, 48)
	_back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Red: leaving forfeits the run, the same semantic every other BACK/EXIT in the game carries.
	# style_menu_button first — style_exit_button recolours the button's EXISTING stylebox, so it
	# needs the shared StyleBoxFlat in place to duplicate rather than the engine default.
	MenuStyle.style_menu_button(_back_btn, 20, 200, 48)
	MenuStyle.style_exit_button(_back_btn)
	UITextStandard.attach(_back_btn,UITextStandard.Role.BODY,{"base_size":20,"keep_color":true})
	_back_btn.pressed.connect(_on_back_pressed)
	title_row.add_child(_back_btn)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 20)
	UITextStandard.attach(_status_label,UITextStandard.Role.CAPTION,{"base_size":20,"keep_color":true})

	root.add_child(_build_tab_header())

	# The bracket fills this area (a plain Control, not a scroll box) and is centred + scaled to it.
	# It clips, so a page parked off to the side during a slide never bleeds over the chrome.
	_view_area = Control.new()
	_view_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view_area.clip_contents = true
	root.add_child(_view_area)
	_view_area.resized.connect(_on_view_area_resized)

	# One page per bracket half, stacked in the same rect and cross-faded on a tab change.
	for tab: int in [TAB_WINNERS, TAB_LOSERS]:
		var page: Control = Control.new()
		page.mouse_filter = Control.MOUSE_FILTER_IGNORE
		page.visible = tab == _active_tab
		_view_area.add_child(page)
		var canvas: TournamentBracketCanvas = TournamentBracketCanvas.new()
		page.add_child(canvas)
		_tabs.append({
			"page": page,
			"canvas": canvas,
			"natural": Vector2.ZERO,
			"nodes": {},
			"pos": {},
			"names": [] as Array[Label],
			"headers": [] as Array[Label],
		})

	# Footer: the one forward action, centred under the bracket and hard to miss.
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	root.add_child(footer)
	_status_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	footer.add_child(_status_label)

	_next_btn = Button.new()
	_next_btn.text = "Next Match"
	_next_btn.custom_minimum_size = Vector2(NEXT_BUTTON_W, NEXT_BUTTON_H)
	_next_btn.add_theme_font_size_override("font_size", 24)
	# Bright green: this is the run's GO button, and the only thing on the footer.
	MenuStyle.apply_button_palette(_next_btn, NEXT_GREEN, NEXT_GREEN_HOVER, NEXT_GREEN_PRESSED,
		NEXT_GREEN.darkened(0.55))
	_next_btn.pressed.connect(func() -> void: next_match_requested.emit())
	footer.add_child(_next_btn)

## The Q / E tab strip: the two bracket names centred between the paging hints, WINNERS on the left
## and LOSERS on the right. Clicking a name jumps straight to it.
func _build_tab_header() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20)

	row.add_child(_make_hint("◄ Q"))
	for tab: int in [TAB_WINNERS, TAB_LOSERS]:
		var btn: Button = Button.new()
		btn.text = TAB_NAMES[tab]
		btn.flat = true
		btn.add_theme_font_size_override("font_size", 26)
		btn.add_theme_constant_override("outline_size", 3)
		btn.add_theme_color_override("font_outline_color", Color.BLACK)
		btn.pressed.connect(_on_tab_button_pressed.bind(tab))
		_tab_buttons.append(btn)
		row.add_child(btn)
	row.add_child(_make_hint("E ►"))
	return row

## A fixed-width paging hint, so the two tab names stay centred whichever page is active.
func _make_hint(text: String) -> Label:
	var hint: Label = Label.new()
	hint.text = text
	hint.custom_minimum_size = Vector2(90, 0)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", COLOR_TAB_IDLE)
	return hint

# ---------------------------------------------------------------------------
# Tab paging
# ---------------------------------------------------------------------------

## Q / E page the bracket. Escape is deliberately NOT handled here — the hosting controller owns it
## (and the confirm dialog owns it while open), so this must not swallow it.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or _tabs.is_empty():
		return
	if _exit_confirm != null and _exit_confirm.visible:
		return
	if event.is_action_pressed("cybergirl_tab_left"):
		get_viewport().set_input_as_handled()
		_change_tab(_wrap(_active_tab - 1), -1.0)
	elif event.is_action_pressed("cybergirl_tab_right"):
		get_viewport().set_input_as_handled()
		_change_tab(_wrap(_active_tab + 1), 1.0)

func _wrap(index: int) -> int:
	return (index + TAB_NAMES.size()) % TAB_NAMES.size()

func _on_tab_button_pressed(tab: int) -> void:
	if tab == _active_tab:
		return
	_change_tab(tab, 1.0 if tab > _active_tab else -1.0)

## Cross-slides from the current page to `target`. `dir` is the direction the incoming page travels
## from (+1 = it enters from the right). Mirrors the paging on the Player Profile screen.
func _change_tab(target: int, dir: float) -> void:
	if _tab_sliding or target == _active_tab or _tabs.size() < 2:
		return
	var outgoing: Control = _tabs[_active_tab]["page"]
	var incoming: Control = _tabs[target]["page"]
	_active_tab = target
	_tab_sliding = true
	_refresh_tab_buttons()

	incoming.size = _view_area.size
	incoming.position = Vector2(dir * TAB_SLIDE_OFFSET, 0.0)
	incoming.modulate.a = 0.0
	incoming.visible = true

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(incoming, "position:x", 0.0, TAB_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(incoming, "modulate:a", 1.0, TAB_SLIDE_DURATION)
	tween.tween_property(outgoing, "position:x", -dir * TAB_SLIDE_OFFSET, TAB_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(outgoing, "modulate:a", 0.0, TAB_SLIDE_DURATION)
	tween.chain().tween_callback(func() -> void:
		outgoing.visible = false
		outgoing.position = Vector2.ZERO
		outgoing.modulate.a = 1.0
		_tab_sliding = false)

## Snaps to a page with no animation — used when a rebuild auto-follows the player's bracket.
func _set_tab_immediate(target: int) -> void:
	if _tabs.size() < 2:
		return
	_active_tab = clampi(target, 0, _tabs.size() - 1)
	for i: int in _tabs.size():
		var page: Control = _tabs[i]["page"]
		page.position = Vector2.ZERO
		page.modulate.a = 1.0
		page.visible = i == _active_tab
	_tab_sliding = false
	_refresh_tab_buttons()

func _refresh_tab_buttons() -> void:
	for i: int in _tab_buttons.size():
		var color: Color = COLOR_PLAYER if i == _active_tab else COLOR_TAB_IDLE
		_tab_buttons[i].add_theme_color_override("font_color", color)
		_tab_buttons[i].add_theme_color_override("font_hover_color", color.lightened(0.2))

# ---------------------------------------------------------------------------
# Bracket layout + build
# ---------------------------------------------------------------------------

func _rebuild_bracket() -> void:
	if _tabs.is_empty() or run == null:
		return

	# Progressive reveal: a match's topological depth (rounds from the seeds) is compared against
	# the depth of the player's next pending match. AI matches in earlier rounds show their result;
	# matches in the current round show only the pairing; deeper future rounds stay TBD. Once the
	# player is finished, the threshold opens fully so the final standings read complete.
	var depths: Dictionary = _compute_depths()
	var next_match: Dictionary = run.next_player_match()
	var next_id: StringName = next_match.get("id", &"")
	var threshold: int = int(depths.get(next_id, REVEAL_ALL)) if not next_match.is_empty() else REVEAL_ALL

	for tab: int in _tabs.size():
		_rebuild_tab(tab, depths, next_id, threshold)

	# Open on the half the player is actually in. setup() is called on entry and after every match,
	# so following the run here is what keeps the board pointed at the next thing that matters.
	_set_tab_immediate(TAB_LOSERS if run.player_current_bracket() == "L" else TAB_WINNERS)
	_on_view_area_resized()
	_refresh_status()
	_refresh_buttons()

func _rebuild_tab(tab: int, depths: Dictionary, next_id: StringName, threshold: int) -> void:
	var state: Dictionary = _tabs[tab]
	var canvas: TournamentBracketCanvas = state["canvas"]
	for child: Node in canvas.get_children():
		child.queue_free()
	# The label registries index nodes that are being freed right now — clear them with the canvas
	# or _apply_label_scale would write into freed labels on the next fit.
	var names: Array[Label] = state["names"]
	var headers: Array[Label] = state["headers"]
	names.clear()
	headers.clear()

	# Build the panels only — where they GO is _layout_tab's job, because the column pitch depends on
	# the size of the view and so has to be re-solved on every resize, not just on a rebuild.
	var nodes: Dictionary = {}
	for m: Dictionary in _matches_for_tab(tab):
		var mode: int = _match_reveal_mode(m, depths, threshold)
		var node: Control = _make_match_node(m, m["id"] == next_id, mode, names, headers)
		node.size = Vector2(NODE_W, NODE_H)
		canvas.add_child(node)
		nodes[m["id"]] = node
	state["nodes"] = nodes
	_layout_tab(tab)

## Positions one page's already-built panels, sizes its canvas and rebuilds its connectors. Split
## out of _rebuild_tab so a window resize can re-solve the column pitch (which depends on the view's
## aspect) without tearing down and rebuilding every panel.
##
## Two passes over the positions: the first uses the minimum pitch purely to MEASURE the page's
## natural height — which the pitch does not affect — and the second applies the pitch solved from
## it. Measuring rather than deriving the height from the row constants keeps this correct if the
## vertical layout ever changes.
func _layout_tab(tab: int) -> void:
	var state: Dictionary = _tabs[tab]
	var canvas: TournamentBracketCanvas = state["canvas"]
	var nodes: Dictionary = state["nodes"]
	if canvas == null or run == null:
		return

	var min_pitch: float = NODE_W + MIN_COL_GAP
	var pos: Dictionary = _compute_positions_for_tab(tab, min_pitch)
	var pitch: float = _column_pitch_for_tab(tab, _measure_extent(pos).y)
	if not is_equal_approx(pitch, min_pitch):
		pos = _compute_positions_for_tab(tab, pitch)
	state["pos"] = pos

	for id: StringName in pos:
		var node: Control = nodes.get(id)
		if node != null and is_instance_valid(node):
			node.position = pos[id]

	state["natural"] = _measure_extent(pos)
	canvas.size = state["natural"]
	canvas.lines = _build_lines_for_tab(tab, pos)
	canvas.queue_redraw()

## The natural size a page needs to hold every node in `pos`, margin included.
func _measure_extent(pos: Dictionary) -> Vector2:
	var max_x: float = 0.0
	var max_y: float = 0.0
	for id: StringName in pos:
		var p: Vector2 = pos[id]
		max_x = maxf(max_x, p.x + NODE_W)
		max_y = maxf(max_y, p.y + NODE_H)
	return Vector2(max_x + MARGIN_X, max_y + MARGIN_X)

## The distance between one column's left edge and the next's, solved so this page FILLS the width
## of the view instead of sitting in a narrow strip down the middle of it.
##
## The canvas is scaled UNIFORMLY, so the only thing deciding whether a page fills the screen is its
## natural ASPECT: the rows fix the natural height, and when the natural width is proportionally
## narrower than the view, the fit is height-limited and every surplus pixel of width shows up as
## dead margin on both sides. The WINNERS page is the bad case — it spans about half the columns of
## the LOSERS page over the same number of rows, so it was the one left visibly cramped. So rather
## than a fixed pitch, the natural width that MATCHES the view's aspect is solved for and the
## difference is spent on the gutters between columns.
##
## Clamped at both ends: never tighter than MIN_COL_GAP (columns would collide) and never wider than
## MAX_COL_GAP (the connectors would degenerate into long empty horizontal runs). Hitting the cap
## just means some margin is left over, which is the behaviour this replaced.
func _column_pitch_for_tab(tab: int, natural_h: float) -> float:
	var min_pitch: float = NODE_W + MIN_COL_GAP
	if _view_area == null or natural_h <= 0.0:
		return min_pitch
	var avail: Vector2 = _view_area.size
	# The region's columns plus the Grand Final's. One column has no gutter to widen.
	var columns: int = _region_max_col(_tab_bracket(tab)) + 2
	if avail.x <= 0.0 or avail.y <= 0.0 or columns < 2:
		return min_pitch
	var target_w: float = natural_h * (avail.x / avail.y)
	var pitch: float = (target_w - MARGIN_X * 2.0 - NODE_W) / float(columns - 1)
	return clampf(pitch, min_pitch, NODE_W + MAX_COL_GAP)

## Every match drawn on a page: its own region, plus the Grand Final, which terminates BOTH trees
## and so appears on both pages.
func _matches_for_tab(tab: int) -> Array:
	var want: String = _tab_bracket(tab)
	var out: Array = []
	for m: Dictionary in run.get_matches():
		var b: String = String(m["bracket"])
		if b == want or b == "GF":
			out.append(m)
	return out

func _tab_bracket(tab: int) -> String:
	return "L" if tab == TAB_LOSERS else "W"

func _on_view_area_resized() -> void:
	if _view_area == null:
		return
	for i: int in _tabs.size():
		var page: Control = _tabs[i]["page"]
		page.size = _view_area.size
		if not _tab_sliding:
			page.position = Vector2.ZERO
		_fit_tab(i)

## Uniformly scales one page's canvas to fit inside the view area and centres it, so the bracket
## fills the available screen (growing the cards + text) instead of sitting at a fixed small size.
## Each page fits INDEPENDENTLY — the Winners and Losers trees have different natural sizes, so they
## resolve to different scales and their labels are derived separately.
func _fit_tab(tab: int) -> void:
	var state: Dictionary = _tabs[tab]
	var canvas: TournamentBracketCanvas = state["canvas"]
	if canvas == null or _view_area == null:
		return
	# Re-lay out first: the column pitch is solved against the view's aspect, so a resize changes the
	# natural size this then fits.
	_layout_tab(tab)
	var natural: Vector2 = state["natural"]
	if natural.x <= 0.0 or natural.y <= 0.0:
		return
	var avail: Vector2 = _view_area.size
	if avail.x <= 0.0 or avail.y <= 0.0:
		return
	var s: float = minf(avail.x / natural.x, avail.y / natural.y)
	s = clampf(s, 0.05, MAX_FIT_SCALE)
	canvas.scale = Vector2(s, s)
	canvas.position = (avail - natural * s) * 0.5
	_apply_label_scale(state, s)

## Restates every node label's font size in natural units so it lands at its target ON-SCREEN size
## once the canvas scale is applied. Called on every fit, so the text holds its size across window
## resizes and across bracket sizes alike.
func _apply_label_scale(state: Dictionary, canvas_scale: float) -> void:
	if canvas_scale <= 0.0:
		return
	# Each derived size is capped against the band its label lives in. A Label's minimum size is at
	# least one line of its font, so an oversized font would silently grow the match panel past
	# NODE_W / NODE_H and desync every position and connector from the layout constants.
	var name_cap: int = mini(MAX_LABEL_FONT, int(NAME_H * 0.6))
	var header_cap: int = mini(MAX_LABEL_FONT, int(HEADER_H * 0.75))
	var name_font: int = clampi(roundi(NAME_PX_ON_SCREEN / canvas_scale), MIN_LABEL_FONT, name_cap)
	var header_font: int = clampi(roundi(HEADER_PX_ON_SCREEN / canvas_scale), MIN_LABEL_FONT, header_cap)
	for label: Label in (state["names"] as Array[Label]):
		if is_instance_valid(label):
			label.add_theme_font_size_override("font_size", name_font)
	for label: Label in (state["headers"] as Array[Label]):
		if is_instance_valid(label):
			label.add_theme_font_size_override("font_size", header_font)

## Computes a top-left pixel position per match for ONE page, laying that page's region out as a
## symmetric tree.
##
## Both axes are derived rather than stacked, which is what makes the bracket read as a bracket:
##
##   y — every column's nodes are spread EVENLY across the page's full height and centred on its
##       axis, ordered by their `row` hint. A round with half as many matches therefore sits at
##       exactly the midpoints of the round before it, giving the classic narrowing tree for free.
##       This replaced positioning each node on the average of its feeders, which looked right for
##       the Winners tree (whose feeders are always adjacent) but scrambled the Losers tree: L3
##       draws from L2 and L4 from L1, so following the feeders SWAPPED the two nodes and printed
##       row 1 above row 0.
##
##   x — the region's own column index, straight through. Splitting the two regions onto separate
##       pages is what let this get simple: a page holds one region, so its columns are already
##       contiguous from 0 and need no spreading to reach the Grand Final, which takes the column
##       immediately after the region's last.
##
##       The LOSERS page is MIRRORED: its columns run right-to-left, so its tree narrows toward the
##       left and the Grand Final terminates on the LEFT edge of the screen. Read side by side with
##       the Winners page (which flows left-to-right into a Grand Final on the right), the two halves
##       fold toward each other the way a printed double-elimination bracket does. The mirror is one
##       column-index flip — every position, connector and fit falls out of it unchanged.
##
## Data-driven throughout: no hardcoded 8-bracket ids, so 16 / 32 render the same way.
func _compute_positions_for_tab(tab: int, col_dx: float) -> Dictionary:
	var pos: Dictionary = {}
	var bracket: String = _tab_bracket(tab)
	var region_max: int = _region_max_col(bracket)
	# The Grand Final takes the column immediately after the region's last, so this is the page's
	# rightmost column index — and, on a mirrored page, the axis the flip reflects around.
	var last_col: int = region_max + 1
	var leaves: int = _winners_leaf_count() if tab == TAB_WINNERS else _losers_leaf_count()
	var height: float = WIN_STEP * float(maxi(leaves, 1))

	# Column occupancy, so a column knows how many nodes it must share the page height between.
	var slots: Dictionary = {}
	for m: Dictionary in _matches_for_tab(tab):
		if String(m["bracket"]) == "GF":
			continue
		var col: int = int(m["col"])
		if not slots.has(col):
			slots[col] = []
		(slots[col] as Array).append(m["id"])
	for col: int in slots:
		(slots[col] as Array).sort_custom(func(a: StringName, b: StringName) -> bool:
			return int(run.matches[a]["row"]) < int(run.matches[b]["row"]))

	# The region first, so the Grand Final can then centre on whichever final feeds it on this page.
	for m: Dictionary in _matches_for_tab(tab):
		if String(m["bracket"]) == "GF":
			continue
		var column: Array = slots.get(int(m["col"]), [])
		var count: int = maxi(column.size(), 1)
		var index: int = maxi(column.find(m["id"]), 0)
		var band: float = height / float(count)
		var y: float = WIN_TOP + band * float(index) + (band - NODE_H) * 0.5
		pos[m["id"]] = Vector2(_column_x(int(m["col"]), tab, last_col, col_dx), y)

	for m: Dictionary in _matches_for_tab(tab):
		if String(m["bracket"]) != "GF":
			continue
		pos[m["id"]] = Vector2(_column_x(last_col, tab, last_col, col_dx), _feeder_avg_y(m, pos))

	return pos

## The left edge of a column on this page. On a mirrored page (LOSERS) the index is reflected around
## `last_col`, which flows the tree right-to-left and lands the Grand Final in column 0's slot — the
## left edge of the screen.
func _column_x(col: int, tab: int, last_col: int, col_dx: float) -> float:
	var index: int = (last_col - col) if _is_mirrored(tab) else col
	return MARGIN_X + float(index) * col_dx

## True on the pages whose columns run right-to-left. Only the LOSERS page mirrors.
func _is_mirrored(tab: int) -> bool:
	return tab == TAB_LOSERS

## Highest column index used by one region.
func _region_max_col(bracket: String) -> int:
	var top: int = 0
	for m: Dictionary in run.matches.values():
		if String(m["bracket"]) == bracket:
			top = maxi(top, int(m["col"]))
	return top

func _losers_leaf_count() -> int:
	var n: int = 0
	for m: Dictionary in run.matches.values():
		if _is_losers_leaf(m):
			n += 1
	return n

## Topological depth (rounds from the seeds) per match: a leaf — both slots seeded — is depth 1;
## every other match is one past the deepest match it feeds from. Drives the progressive reveal.
func _compute_depths() -> Dictionary:
	var depth: Dictionary = {}
	for id: StringName in run.match_order:
		var m: Dictionary = run.matches[id]
		var d: int = 1
		for src: Dictionary in [m["src_a"], m["src_b"]]:
			var t: String = String(src.get("type", ""))
			if t == "winner" or t == "loser":
				var rid: StringName = src.get("match", &"")
				if depth.has(rid):
					d = maxi(d, int(depth[rid]) + 1)
		depth[id] = d
	return depth

## True if either resolved slot of this match is the human player.
func _match_has_player(m: Dictionary) -> bool:
	for idx: int in [int(m["a"]), int(m["b"])]:
		if idx >= 0 and idx < run.entrants.size() and run.entrants[idx].get("is_player", false):
			return true
	return false

## How much of a match to reveal. The player's own matches always show (result once played).
## AI matches reveal by round depth relative to where the player currently is.
func _match_reveal_mode(m: Dictionary, depths: Dictionary, threshold: int) -> int:
	if _match_has_player(m):
		return REVEAL_FULL if m["played"] else REVEAL_MATCHUP
	var d: int = int(depths.get(m["id"], 1))
	if d < threshold:
		return REVEAL_FULL
	if d <= threshold:
		return REVEAL_MATCHUP
	return REVEAL_HIDDEN

## A Winners-bracket match whose two slots are both seeds — the leftmost column of the WB tree.
func _is_winners_leaf(m: Dictionary) -> bool:
	return m["bracket"] == "W" \
		and String(m["src_a"].get("type", "")) == "seed" \
		and String(m["src_b"].get("type", "")) == "seed"

## A Losers-bracket match with no Losers-bracket feeder (its slots are WB drop-downs only) — the
## leftmost column of the LB tree.
func _is_losers_leaf(m: Dictionary) -> bool:
	if m["bracket"] != "L":
		return false
	for src: Dictionary in [m["src_a"], m["src_b"]]:
		var ref_id: StringName = src.get("match", &"")
		if ref_id != &"" and run.matches.has(ref_id) and run.matches[ref_id]["bracket"] == "L":
			return false
	return true

func _winners_leaf_count() -> int:
	var n: int = 0
	for m: Dictionary in run.matches.values():
		if _is_winners_leaf(m):
			n += 1
	return n

## Average y of this match's feeders that are PRESENT ON THIS PAGE — used for the Grand Final, whose
## two feeders (the Winners Final and the Losers Final) live on different pages, so on each page it
## centres on the one that is actually drawn there.
func _feeder_avg_y(m: Dictionary, pos: Dictionary) -> float:
	var ys: Array = []
	for src: Dictionary in [m["src_a"], m["src_b"]]:
		var ref_id: StringName = src.get("match", &"")
		if pos.has(ref_id):
			ys.append((pos[ref_id] as Vector2).y)
	return _avg(ys) if not ys.is_empty() else WIN_TOP

func _avg(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / float(values.size())

## Builds the connector polylines feeding each match from its two sources.
func _build_lines_for_tab(tab: int, pos: Dictionary) -> Array:
	var out: Array = []
	var mirrored: bool = _is_mirrored(tab)
	for m: Dictionary in _matches_for_tab(tab):
		var dest: Vector2 = pos.get(m["id"], Vector2.ZERO)
		var color: Color = _bracket_color(String(m["bracket"]))
		_maybe_line(out, m["src_a"], dest, pos, color, mirrored)
		_maybe_line(out, m["src_b"], dest, pos, color, mirrored)
	return out

## One connector, as the classic bracket elbow: straight out of the middle of the feeder's facing
## edge, one vertical leg in the gutter between the columns, then straight into the middle of the
## destination's facing edge. Three axis-aligned segments and no more — the shortest orthogonal
## route between the two nodes.
##
## Both of a node's feeders aim at the SAME point (the destination's edge midpoint) and share the
## SAME gutter fraction, so their two vertical legs land on one x and their final horizontals lie on
## top of each other. That coincidence is the point: the pair draws the "]" junction bar a printed
## bracket uses, two lines merging into one as they advance a round.
##
## This replaced a route that went over the TOP of the destination and aimed at the individual
## entrant SLOT its winner would fill. That distinction cost a five-segment detour per line and two
## separate gutter channels to keep the pair apart, which read as flowchart routing rather than a
## bracket. Which slot a winner lands in is not information the bracket needs to carry.
func _maybe_line(out: Array, src: Dictionary, dest: Vector2, pos: Dictionary,
		color: Color, mirrored: bool) -> void:
	var t: String = String(src.get("type", ""))
	if t != "winner" and t != "loser":
		return
	var ref_id: StringName = src.get("match", &"")
	# A feeder that isn't on this page (the Grand Final's other finalist) simply draws no line —
	# this is the whole cross-page link check, and it falls out of the per-page position table.
	if not pos.has(ref_id):
		return
	var feeder: Vector2 = pos[ref_id]
	# The feeder is in the previous column: to the LEFT on a normal page, to the RIGHT on a mirrored
	# one. The line leaves whichever edge faces the destination and enters the destination on the
	# same side, so a mirrored page reads as the plain horizontal reflection it is.
	var from: Vector2 = feeder + Vector2(0.0 if mirrored else NODE_W, NODE_H * 0.5)
	var to: Vector2 = dest + Vector2(NODE_W if mirrored else 0.0, NODE_H * 0.5)
	# Level with its feeder (the Grand Final always is — it centres on the one final drawn on this
	# page) means there is no elbow to draw: emit the plain horizontal rather than a route with a
	# zero-length vertical leg, which antialiased draw_polyline renders as a blob at the joint.
	if is_equal_approx(from.y, to.y):
		out.append({"points": PackedVector2Array([from, to]), "color": color, "width": LINE_WIDTH})
		return
	var channel_x: float = lerpf(to.x, from.x, CHANNEL_FRAC)
	out.append({
		"points": PackedVector2Array([
			from, Vector2(channel_x, from.y), Vector2(channel_x, to.y), to,
		]),
		"color": color,
		"width": LINE_WIDTH,
	})

func _bracket_color(bracket: String) -> Color:
	match bracket:
		"W":
			return COLOR_WIN
		"L":
			return COLOR_LOS
		_:
			return COLOR_GF

# ---------------------------------------------------------------------------
# Match node
# ---------------------------------------------------------------------------

## One match: the round label across the top, then the two entrants SIDE BY SIDE under it,
## separated by a "vs".
func _make_match_node(m: Dictionary, is_next: bool, mode: int, names: Array[Label],
		headers: Array[Label]) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#1B2230")
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(3 if is_next else 1)
	sb.border_color = COLOR_PLAYER if is_next else _bracket_color(String(m["bracket"])).darkened(0.2)
	sb.set_content_margin_all(NODE_PAD)
	panel.add_theme_stylebox_override("panel", sb)
	panel.tooltip_text = String(m["round_label"])

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", int(HEADER_GAP))
	panel.add_child(vbox)

	var header: Label = Label.new()
	header.text = String(m["round_label"])
	header.custom_minimum_size = Vector2(0, HEADER_H)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", HEADER_FONT)
	header.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	headers.append(header)
	vbox.add_child(header)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	vbox.add_child(row)

	row.add_child(_make_slot(m, int(m["a"]), mode, names))

	var vs: Label = Label.new()
	vs.text = "vs"
	vs.custom_minimum_size = Vector2(VS_W, 0)
	vs.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vs.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vs.add_theme_font_size_override("font_size", HEADER_FONT)
	vs.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	# Scaled with the NAMES, not the headers: the round label is now twice its old size, and a "vs"
	# that grew with it would both out-shout the entrants and outgrow the VS_W divider column it has
	# to fit inside (a Label wider than its band widens the whole node).
	names.append(vs)
	row.add_child(vs)

	row.add_child(_make_slot(m, int(m["b"]), mode, names))
	return panel

## One entrant: a large portrait with the deck name centred UNDERNEATH it. A settled winner gets a
## green ✓ badged over the top-right of the portrait (there is no room for a marker column now that
## the two entrants sit side by side, and on the picture is where it reads fastest anyway) AND a
## green frame around the whole slot; the loser gets a red one. The frames are what let a whole
## column of settled matches be read at a glance, without hunting for the ✓ on each portrait.
##
## The frame is the slot BOX's own border, and its width is reserved as content margin in every
## state (transparent while the match is unsettled). So a result recolours the frame without moving
## anything: the slot's outer footprint stays SLOT_W × SLOT_H, and the node's width stays exactly
## SLOT_W * 2 + VS_W + padding — the value every position and connector is computed from.
func _make_slot(m: Dictionary, entrant_idx: int, mode: int, names: Array[Label]) -> Control:
	var root: PanelContainer = PanelContainer.new()
	root.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
	root.add_theme_stylebox_override("panel", _result_frame_style(Color(0, 0, 0, 0)))

	var col: VBoxContainer = VBoxContainer.new()
	col.custom_minimum_size = Vector2(SLOT_INNER_W, 0)
	col.add_theme_constant_override("separation", int(SLOT_GAP))
	root.add_child(col)

	# A plain Control host so the portrait can fill it while the ✓ badge floats on top of it.
	var pic_wrap: Control = Control.new()
	pic_wrap.custom_minimum_size = Vector2(SLOT_INNER_W, PROFILE_PX)
	pic_wrap.clip_contents = true
	col.add_child(pic_wrap)

	var pic: TextureRect = TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic_wrap.add_child(pic)

	var marker: Label = Label.new()
	marker.anchor_left = 1.0
	marker.anchor_right = 1.0
	marker.offset_left = -52.0
	marker.offset_right = -6.0
	marker.offset_top = 6.0
	marker.offset_bottom = 52.0
	marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	marker.add_theme_font_size_override("font_size", NAME_FONT)
	marker.add_theme_constant_override("outline_size", 6)
	marker.add_theme_color_override("font_outline_color", Color.BLACK)
	names.append(marker)
	pic_wrap.add_child(marker)

	var name_label: Label = Label.new()
	name_label.custom_minimum_size = Vector2(SLOT_INNER_W, NAME_H)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.max_lines_visible = 2
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", NAME_FONT)
	names.append(name_label)
	col.add_child(name_label)

	# A not-yet-revealed future round, or an unresolved slot, reads as TBD with no art.
	if mode == REVEAL_HIDDEN or entrant_idx < 0 or entrant_idx >= run.entrants.size():
		name_label.text = "TBD"
		name_label.add_theme_color_override("font_color", COLOR_TBD)
		return root

	var entrant: Dictionary = run.entrants[entrant_idx]
	name_label.text = String(entrant.get("name", "Rival"))

	var card_id: StringName = entrant.get("profile_card_id", &"")
	if card_id != &"":
		var tex: Texture2D = CardDatabase.get_card_texture(card_id)
		if tex != null:
			pic.texture = tex

	# Winner/loser colouring only once this round has fully resolved for the viewer (REVEAL_FULL):
	# settled winner framed green (✓), loser framed red (dimmed art). A still-in-progress round shows
	# the pairing neutrally — player accent for the player, white otherwise, and no frame either way.
	var show_result: bool = mode == REVEAL_FULL and bool(m["played"])
	if show_result and int(m["winner"]) == entrant_idx:
		name_label.add_theme_color_override("font_color", COLOR_WINNER)
		marker.text = "✓"
		marker.add_theme_color_override("font_color", COLOR_WINNER)
		root.add_theme_stylebox_override("panel", _result_frame_style(COLOR_WINNER))
	elif show_result and int(m["loser"]) == entrant_idx:
		name_label.add_theme_color_override("font_color", COLOR_LOSER)
		pic.modulate = Color(1, 1, 1, 0.5)
		root.add_theme_stylebox_override("panel", _result_frame_style(COLOR_LOSER))
	elif entrant.get("is_player", false):
		name_label.add_theme_color_override("font_color", COLOR_PLAYER)
	else:
		name_label.add_theme_color_override("font_color", Color.WHITE)

	return root

## A slot box: border only, no fill, so the portrait reads unobstructed. The border width is also
## the content margin, so the transparent (unsettled) state reserves exactly the space the green /
## red frame will occupy and a result never nudges the layout.
func _result_frame_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = color
	style.set_border_width_all(RESULT_FRAME_WIDTH)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(float(RESULT_FRAME_WIDTH))
	return style

# ---------------------------------------------------------------------------
# Status + buttons
# ---------------------------------------------------------------------------

func _refresh_status() -> void:
	if _status_label == null or run == null:
		return
	if run.player_won_tournament():
		_status_label.text = "CHAMPION — you won the tournament!"
		_status_label.add_theme_color_override("font_color", COLOR_WINNER)
	elif run.player_eliminated():
		_status_label.text = "Eliminated. Press Back to return to the Campaign."
		_status_label.add_theme_color_override("font_color", COLOR_LOSER)
	elif run.player_just_dropped_to_losers():
		_status_label.text = "Dropped to the Losers Bracket — one more loss ends your run."
		_status_label.add_theme_color_override("font_color", COLOR_LOSER)
	else:
		var bracket: String = run.player_current_bracket()
		match bracket:
			"L":
				_status_label.text = "Losers Bracket — win to survive."
				_status_label.add_theme_color_override("font_color", COLOR_LOSER)
			"GF":
				_status_label.text = "Grand Final — winner takes the tournament; no reset."
				_status_label.add_theme_color_override("font_color", COLOR_GF)
			_:
				_status_label.text = "Winners Bracket — keep advancing."
				_status_label.add_theme_color_override("font_color", COLOR_WIN)

func _refresh_buttons() -> void:
	if run == null:
		return
	# Read-only viewers (multiplayer contestants/spectators) can't drive the bracket — only the
	# tournament leader advances. Hide both controls and show a waiting hint instead.
	if read_only:
		_next_btn.visible = false
		_back_btn.visible = false
		return
	_next_btn.visible = true
	_back_btn.visible = true
	var finished: bool = run.is_player_finished()
	_next_btn.disabled = finished or run.next_player_match().is_empty()
	_next_btn.visible = not finished
	_back_btn.text = "Done" if finished else ("Return to Campaign" if resumable else "Exit to Campaign")

## Leaving mid-run abandons the tournament, so it is gated behind a confirmation — the bracket is
## several matches of progress and the button sits in a corner that is easy to hit by accident.
## Once the run is finished the button is just "Done" and closes straight out: there is nothing
## left to lose at that point, and a prompt would only be in the way.
func _on_back_pressed() -> void:
	if resumable or run != null and run.is_player_finished():
		back_requested.emit()
		return
	if _exit_confirm == null:
		_exit_confirm = StyledConfirmDialog.new()
		_exit_confirm.setup(
			"Leave Tournament",
			"Are you sure you want to exit to the Campaign?\nYour tournament run will be abandoned and its progress lost.",
			"Exit", "Keep Playing")
		# Stay interactive even if a parent layer pauses the scene tree.
		_exit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		_exit_confirm.confirmed.connect(func() -> void: back_requested.emit())
		add_child(_exit_confirm)
	_exit_confirm.popup()
