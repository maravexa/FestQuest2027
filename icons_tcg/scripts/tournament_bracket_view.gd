## TournamentBracketView — a reusable, drawn DOUBLE-ELIMINATION bracket screen.
##
## Renders a TournamentRun as a classic bracket: profile-picture entrant slots at each match
## node, connected by lines that route winners across the top (Winners) bracket and losers
## through the bottom (Losers) bracket into a single Grand Final. The player's next match is
## highlighted. The host plays that match and calls setup() again to refresh the board.
##
## The whole bracket is laid out at a fixed natural size, then uniformly scaled to FILL the
## available screen (centred), so it grows with the window instead of sitting cramped in a
## scroll box — the profile pictures and labels scale up with it.
##
## Results are revealed PROGRESSIVELY: a non-player (AI-vs-AI) match only shows its winner/loser
## once the player has reached a later round, so the bracket isn't spoiled to the final standings
## the moment it opens. Earlier rounds fill in as the player advances.
##
## Reuse contract (Campaign now, Multiplayer later): pure component — it never references its
## host. It exposes two signals and is driven entirely through setup(run):
##   - next_match_requested — the player pressed "Next Match" (host launches the next battle).
##   - back_requested        — the player pressed Back/Done (host leaves the tournament).
class_name TournamentBracketView
extends Control

signal next_match_requested
signal back_requested

const NODE_W: float = 188.0
const HEADER_H: float = 16.0
const SLOT_H: float = 34.0
const NODE_H: float = HEADER_H + SLOT_H * 2.0  # 84
const COL_DX: float = NODE_W + 70.0
const MARGIN_X: float = 24.0
const WIN_TOP: float = 16.0
const WIN_STEP: float = 104.0
const REGION_GAP: float = 64.0
const PROFILE_PX: float = 30.0

## Slot/header label font sizes (the bracket scales above these to fill the screen).
const HEADER_FONT: int = 11
const NAME_FONT: int = 15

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

var run: TournamentRun = null

## When true the Next / Back controls are hidden — used by multiplayer contestants and spectators,
## who follow the leader's authoritative bracket and cannot advance it themselves.
var read_only: bool = false

var _built: bool = false
var _view_area: Control = null
var _canvas: TournamentBracketCanvas = null
var _status_label: Label = null
var _next_btn: Button = null
var _back_btn: Button = null
## Computed top-left pixel position per match id.
var _pos: Dictionary = {}
## Natural (unscaled) pixel extent of the laid-out bracket, used by the fill-to-view scaling.
var _natural_size: Vector2 = Vector2.ZERO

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
	bg.color = Color("#10141C")
	add_child(bg)

	var root: VBoxContainer = VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 8)
	root.offset_left = 16
	root.offset_top = 12
	root.offset_right = -16
	root.offset_bottom = -12
	add_child(root)

	var title: Label = Label.new()
	title.text = "TOURNAMENT — Double Elimination"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color.WHITE)
	root.add_child(title)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 16)
	root.add_child(_status_label)

	# The bracket fills this area (a plain Control, not a scroll box) and is centred + scaled to it.
	_view_area = Control.new()
	_view_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view_area.clip_contents = true
	root.add_child(_view_area)
	_view_area.resized.connect(_fit_canvas_to_view)

	_canvas = TournamentBracketCanvas.new()
	_view_area.add_child(_canvas)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	root.add_child(footer)

	_next_btn = Button.new()
	_next_btn.text = "Next Match"
	_next_btn.custom_minimum_size = Vector2(180, 44)
	_next_btn.pressed.connect(func() -> void: next_match_requested.emit())
	footer.add_child(_next_btn)

	_back_btn = Button.new()
	_back_btn.text = "Back to Campaign"
	_back_btn.custom_minimum_size = Vector2(180, 44)
	_back_btn.pressed.connect(func() -> void: back_requested.emit())
	footer.add_child(_back_btn)

# ---------------------------------------------------------------------------
# Bracket layout + build
# ---------------------------------------------------------------------------

func _rebuild_bracket() -> void:
	if _canvas == null or run == null:
		return
	for child: Node in _canvas.get_children():
		child.queue_free()
	_compute_positions()

	# Progressive reveal: a match's topological depth (rounds from the seeds) is compared against
	# the depth of the player's next pending match. AI matches in earlier rounds show their result;
	# matches in the current round show only the pairing; deeper future rounds stay TBD. Once the
	# player is finished, the threshold opens fully so the final standings read complete.
	var depths: Dictionary = _compute_depths()
	var next_match: Dictionary = run.next_player_match()
	var next_id: StringName = next_match.get("id", &"")
	var threshold: int = int(depths.get(next_id, REVEAL_ALL)) if not next_match.is_empty() else REVEAL_ALL

	var max_x: float = 0.0
	var max_y: float = 0.0
	for m: Dictionary in run.get_matches():
		var p: Vector2 = _pos.get(m["id"], Vector2.ZERO)
		var mode: int = _match_reveal_mode(m, depths, threshold)
		var node: Control = _make_match_node(m, m["id"] == next_id, mode)
		node.position = p
		node.size = Vector2(NODE_W, NODE_H)
		_canvas.add_child(node)
		max_x = maxf(max_x, p.x + NODE_W)
		max_y = maxf(max_y, p.y + NODE_H)

	_natural_size = Vector2(max_x + MARGIN_X, max_y + MARGIN_X)
	_canvas.size = _natural_size
	_canvas.lines = _build_lines()
	_canvas.queue_redraw()
	_fit_canvas_to_view()
	_refresh_status()
	_refresh_buttons()

## Uniformly scales the bracket canvas to fit inside the view area and centres it, so the bracket
## fills the available screen (growing the cards + text) instead of sitting at a fixed small size.
func _fit_canvas_to_view() -> void:
	if _canvas == null or _view_area == null:
		return
	if _natural_size.x <= 0.0 or _natural_size.y <= 0.0:
		return
	var avail: Vector2 = _view_area.size
	if avail.x <= 0.0 or avail.y <= 0.0:
		return
	var s: float = minf(avail.x / _natural_size.x, avail.y / _natural_size.y)
	s = clampf(s, 0.05, MAX_FIT_SCALE)
	_canvas.scale = Vector2(s, s)
	var scaled: Vector2 = _natural_size * s
	_canvas.position = (avail - scaled) * 0.5

## Forward pass over the run's topological match_order (each match only references earlier ids),
## computing a top-left pixel position per match. Leaves (detected from their sources, so any
## bracket size works) are stacked at fixed rows; every other match is centred on the vertical
## midpoint of its same-region feeders, giving the classic narrowing bracket shape. Data-driven:
## no hardcoded 8-bracket ids, so 16 / 32 render the same way.
func _compute_positions() -> void:
	_pos.clear()
	# Push the Losers region below however many Winners-bracket leaf rows this bracket has.
	var losers_top: float = WIN_TOP + WIN_STEP * float(maxi(_winners_leaf_count(), 1)) + REGION_GAP
	for id: StringName in run.match_order:
		var m: Dictionary = run.matches[id]
		var x: float = MARGIN_X + float(m["col"]) * COL_DX
		var y: float = 0.0
		if _is_winners_leaf(m):
			y = WIN_TOP + float(m["row"]) * WIN_STEP
		elif _is_losers_leaf(m):
			y = losers_top + float(m["row"]) * WIN_STEP
		elif m["bracket"] == "GF":
			y = _source_feeder_avg_y(m)
		else:
			y = _same_region_feeder_y(m)
		_pos[id] = Vector2(x, y)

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

## Average y of every match this match's sources reference (any region) — used for the Grand
## Final, which is fed by the Winners Final and the Losers Final.
func _source_feeder_avg_y(m: Dictionary) -> float:
	var ys: Array = []
	for src: Dictionary in [m["src_a"], m["src_b"]]:
		var ref_id: StringName = src.get("match", &"")
		if _pos.has(ref_id):
			ys.append(_pos[ref_id].y)
	return _avg(ys) if not ys.is_empty() else WIN_TOP

## Average top-left y of the matches feeding `m` that sit in the same bracket region (so a
## Winners node centres among Winners feeders and a Losers node among Losers feeders). Falls
## back to all match feeders, then to the node's own row, if none qualify.
func _same_region_feeder_y(m: Dictionary) -> float:
	var ys: Array = []
	var any: Array = []
	for src: Dictionary in [m["src_a"], m["src_b"]]:
		var t: String = String(src.get("type", ""))
		if t != "winner" and t != "loser":
			continue
		var ref_id: StringName = src.get("match", &"")
		if not _pos.has(ref_id):
			continue
		any.append(_pos[ref_id].y)
		if run.matches[ref_id]["bracket"] == m["bracket"]:
			ys.append(_pos[ref_id].y)
	if not ys.is_empty():
		return _avg(ys)
	if not any.is_empty():
		return _avg(any)
	return WIN_TOP + float(m["row"]) * WIN_STEP

func _avg(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / float(values.size())

## Builds the orthogonal connector polylines from each match's feeders into its two input slots.
func _build_lines() -> Array:
	var out: Array = []
	for id: StringName in run.match_order:
		var m: Dictionary = run.matches[id]
		var dest: Vector2 = _pos[id]
		var color: Color = _bracket_color(m["bracket"])
		_maybe_line(out, m["src_a"], dest, HEADER_H + SLOT_H * 0.5, color)
		_maybe_line(out, m["src_b"], dest, HEADER_H + SLOT_H * 1.5, color)
	return out

func _maybe_line(out: Array, src: Dictionary, dest: Vector2, slot_cy: float, color: Color) -> void:
	var t: String = String(src.get("type", ""))
	if t != "winner" and t != "loser":
		return
	var ref_id: StringName = src.get("match", &"")
	if not _pos.has(ref_id):
		return
	var from: Vector2 = _pos[ref_id] + Vector2(NODE_W, NODE_H * 0.5)
	var to: Vector2 = dest + Vector2(0.0, slot_cy)
	var mid_x: float = (from.x + to.x) * 0.5
	var points: PackedVector2Array = PackedVector2Array([
		from, Vector2(mid_x, from.y), Vector2(mid_x, to.y), to,
	])
	out.append({"points": points, "color": color, "width": 2.0})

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

func _make_match_node(m: Dictionary, is_next: bool, mode: int) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#1B2230")
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(3 if is_next else 1)
	sb.border_color = COLOR_PLAYER if is_next else _bracket_color(m["bracket"]).darkened(0.2)
	sb.set_content_margin_all(4)
	panel.add_theme_stylebox_override("panel", sb)
	panel.tooltip_text = String(m["round_label"])

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	panel.add_child(vbox)

	var header: Label = Label.new()
	header.text = String(m["round_label"])
	header.add_theme_font_size_override("font_size", HEADER_FONT)
	header.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	vbox.add_child(header)

	vbox.add_child(_make_slot(m, int(m["a"]), mode))
	vbox.add_child(_make_slot(m, int(m["b"]), mode))
	return panel

func _make_slot(m: Dictionary, entrant_idx: int, mode: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, SLOT_H)
	row.add_theme_constant_override("separation", 6)

	var pic: TextureRect = TextureRect.new()
	pic.custom_minimum_size = Vector2(PROFILE_PX, PROFILE_PX)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	row.add_child(pic)

	var name_label: Label = Label.new()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", NAME_FONT)
	row.add_child(name_label)

	var marker: Label = Label.new()
	marker.add_theme_font_size_override("font_size", NAME_FONT)
	marker.custom_minimum_size = Vector2(16, 0)
	row.add_child(marker)

	# A not-yet-revealed future round, or an unresolved slot, reads as TBD with no art.
	if mode == REVEAL_HIDDEN or entrant_idx < 0 or entrant_idx >= run.entrants.size():
		name_label.text = "TBD"
		name_label.add_theme_color_override("font_color", COLOR_TBD)
		return row

	var entrant: Dictionary = run.entrants[entrant_idx]
	name_label.text = String(entrant.get("name", "Rival"))

	var card_id: StringName = entrant.get("profile_card_id", &"")
	if card_id != &"":
		var tex: Texture2D = CardDatabase.get_card_texture(card_id)
		if tex != null:
			pic.texture = tex

	# Winner/loser colouring only once this round has fully resolved for the viewer (REVEAL_FULL):
	# settled winner in green (✓), loser in red (dimmed art). A still-in-progress round shows the
	# pairing neutrally — player accent for the player, white otherwise.
	var show_result: bool = mode == REVEAL_FULL and bool(m["played"])
	if show_result and int(m["winner"]) == entrant_idx:
		name_label.add_theme_color_override("font_color", COLOR_WINNER)
		marker.text = "✓"
		marker.add_theme_color_override("font_color", COLOR_WINNER)
	elif show_result and int(m["loser"]) == entrant_idx:
		name_label.add_theme_color_override("font_color", COLOR_LOSER)
		pic.modulate = Color(1, 1, 1, 0.5)
	elif entrant.get("is_player", false):
		name_label.add_theme_color_override("font_color", COLOR_PLAYER)
	else:
		name_label.add_theme_color_override("font_color", Color.WHITE)

	return row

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
				_status_label.text = "Grand Final — win it all."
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
	_back_btn.text = "Done" if finished else "Back to Campaign"
