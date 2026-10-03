## MatchResultOverlay — the end-of-match screen for every mini-game layer except Icons TCG.
##
## Content only: the layout is VictoryScreenFrame's shared five-band screen (title band, three equal
## body columns, action bar). Icons TCG's PostGameController is the other subclass — the two screens
## are the same screen, differing only in what they put in the columns.
##
## Before this it was a small centred VICTORY / DEFEAT headline with one or two buttons, and before
## THAT it was three hand-rolled end screens that had drifted apart in every respect a player can
## see: the headline was 32 px (Empire Icon), 40 px (Icon Brawl) or 96 px (Icons TD); the win/lose
## colours were two different greens and two different reds; Brawl framed itself with a bespoke
## stylebox; and only Icons TD dimmed the match behind it.
##
## Usage — a host supplies its own match's numbers; every key is optional:
##     var over := MatchResultOverlay.new()
##     add_child(over)
##     over.setup(won, {
##         "context": &"td_play",
##         "note": TDFormat.stars_text(stars), "note_color": MatchResultOverlay.STAR_COLOR,
##         "review_headings": ["STAT", "RESULT"],
##         "review_rows": [["Waves Survived", "7 / 10"], ["Enemies Killed", "84"]],
##         "reward_lines": ["Level cleared", "★★☆"],
##         "show_retry": true,
##     })
##     over.continue_requested.connect(...)
##
## A column the host says nothing about shows its empty-state line rather than collapsing, so the
## screen keeps one shape across every layer and every match outcome.
class_name MatchResultOverlay
extends VictoryScreenFrame

signal retry_requested
signal continue_requested

## Colour for a star line / headline achievement in the title band.
const STAR_COLOR: Color = MenuStyle.COIN_GOLD

## The canonical column titles. A host may override them with opts.columns, but the three roles
## (what happened / what you fought for / what you got) are meant to be the same everywhere.
const DEFAULT_COLUMNS: PackedStringArray = ["POST GAME REVIEW", "SPOILS OF WAR", "REWARDS"]

## Fraction of its column a centred spoils line may occupy before it wraps.
const _CENTRED_LINE_WIDTH_RATIO: float = 0.85

# Kept as named members because hosts and tools/verify_shared_widgets.gd reach for them.
var _title_label: Label = null
var _subtitle_label: Label = null
var _stars_label: Label = null
var _retry_btn: Button = null
var _continue_btn: Button = null

var _context: StringName = &""
## The centred spoils lines, whose wrap width is pinned to the column and so must follow a resize.
var _centred_lines: Array[Label] = []


func _init() -> void:
	# Swallow input so a decided match cannot be clicked through, and keep running while the match
	# tree behind it is paused.
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS


func text_context() -> StringName:
	return _context


## Builds the overlay for a finished match. opts (all optional):
##   context: StringName        — this layer's UIThemeMgr text context (&"td_play", …).
##   tabbed: bool               — use one tabbed body instead of side-by-side columns.
##   columns: PackedStringArray — column titles; defaults to DEFAULT_COLUMNS.
##   subtitle: String           — the line under the result word.
##   note / stars_text: String  — the third title-band line. `stars_text` is the older name Icons TD
##                                passes (a formatted star string, not a COUNT, so shared/ never has
##                                to reach into a mini-game for its formatter) and is shown on a win
##                                only; `note` is shown either way.
##   note_color: Color          — colour for that line (defaults to STAR_COLOR for a star line).
##   review_headings: PackedStringArray — header row of the review table.
##   review_rows: Array         — one Array[String] per row: [name, value, …].
##   review_colors: Array[Color]— per value column, applied to every row.
##   review_empty: String       — shown when review_rows is empty.
##   spoils_lines: Array        — lines for the middle column (String, or {text, color}).
##   spoils_empty: String       — shown when spoils_lines is empty.
##   reward_lines: Array        — lines for the right column (String, or {text, color}).
##   rewards_empty: String      — shown when reward_lines is empty.
##   show_retry: bool           — include a Retry button (default true).
##   retry_label: String        — default "RETRY".
##   continue_label: String     — default "CONTINUE".
func setup(won: bool, opts: Dictionary = {}) -> void:
	_context = StringName(opts.get("context", &""))

	var columns: PackedStringArray = opts.get("columns", DEFAULT_COLUMNS)
	build_frame(columns, [], bool(opts.get("tabbed", false)))
	_centred_lines.clear()
	_title_label = title_label
	_subtitle_label = subtitle_label

	set_result(won)
	set_subtitle(str(opts.get("subtitle", "")))

	# `stars_text` is a win-only achievement line; `note` is unconditional. Either lands on the
	# title band's third row.
	var note: String = str(opts.get("note", ""))
	var stars_text: String = str(opts.get("stars_text", ""))
	var from_stars: bool = note == "" and won and stars_text != ""
	if from_stars:
		note = stars_text
	set_note(note, opts.get("note_color", STAR_COLOR if from_stars else Color(0, 0, 0, 0)))
	_stars_label = note_label if from_stars else null

	_fill_review(opts)
	# The spoils column holds one headline statement, so it is centred in its third and set larger;
	# the rewards column is an itemised list and reads top-down from the left like the review table.
	if columns.size() > 1:
		_fill_lines(column_bodies[1], opts.get("spoils_lines", []),
			str(opts.get("spoils_empty", "Nothing was fought over this match.")), true)
	if columns.size() > 2:
		_fill_lines(column_bodies[2], opts.get("reward_lines", []),
			str(opts.get("rewards_empty", "No rewards from this match.")), false)

	_retry_btn = null
	if bool(opts.get("show_retry", true)):
		_retry_btn = add_action(str(opts.get("retry_label", "Retry")), false)
		_retry_btn.pressed.connect(func() -> void: retry_requested.emit())

	_continue_btn = add_action(str(opts.get("continue_label", "Continue")), true)
	_continue_btn.pressed.connect(func() -> void: continue_requested.emit())

	# build_frame() replaced every child, so the sizing pass the frame runs from _ready() has to be
	# re-run by hand for a setup() that lands after it.
	_on_frame_resized()


## The centred spoils lines wrap against a fixed fraction of the column, so their width has to be
## re-pinned whenever the window (and so the column) changes size.
func _on_frame_resized() -> void:
	var width: float = column_content_width() * _CENTRED_LINE_WIDTH_RATIO
	for lbl: Label in _centred_lines:
		if is_instance_valid(lbl):
			lbl.custom_minimum_size.x = width


## The review column: a stat table when the host supplies rows, its empty line otherwise.
func _fill_review(opts: Dictionary) -> void:
	if column_bodies.is_empty():
		return
	var body: VBoxContainer = column_bodies[0]
	var rows: Array = opts.get("review_rows", [])
	if rows.is_empty():
		make_body_line(body, str(opts.get("review_empty", "No match stats were recorded.")),
			UITextStandard.Role.CAPTION, Color(0, 0, 0, 0), EMPTY_LINE_PX)
		return

	var headings: PackedStringArray = opts.get("review_headings", PackedStringArray())
	if not headings.is_empty():
		make_stat_header(body, headings)
		body.add_child(HSeparator.new())

	var colors: Array[Color] = []
	for c: Variant in opts.get("review_colors", []) as Array:
		colors.append(c)

	var table: VBoxContainer = VBoxContainer.new()
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table.add_theme_constant_override("separation", 2)
	body.add_child(table)
	for row: Variant in rows:
		var cells: PackedStringArray = PackedStringArray()
		for cell: Variant in row as Array:
			cells.append(str(cell))
		make_stat_row(table, cells, colors)


## A column of plain lines. Each entry is a String, or a {text, color, base_px} Dictionary —
## `base_px` overrides the authored size for that one line, which is how a host puts a display-sized
## flourish (Icons TD's star row) in an otherwise body-sized column. `centred` puts
## the block in the middle of its column at headline size (the spoils column); otherwise the lines
## stack from the top at body size (the rewards column).
func _fill_lines(body: VBoxContainer, lines: Array, empty_text: String, centred: bool) -> void:
	var host: VBoxContainer = body
	if centred:
		var centre: CenterContainer = CenterContainer.new()
		centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(centre)
		host = VBoxContainer.new()
		host.add_theme_constant_override("separation", 8)
		centre.add_child(host)

	var base_px: int = SUBTITLE_PX if centred else BODY_LINE_PX
	if lines.is_empty():
		var empty: Label = make_body_line(host, empty_text, UITextStandard.Role.SUBTITLE,
			Color(0, 0, 0, 0), EMPTY_LINE_PX, centred)
		if centred:
			_centred_lines.append(empty)
		return

	for line: Variant in lines:
		var text: String = ""
		var color: Color = Color(0, 0, 0, 0)
		var px: int = base_px
		if line is Dictionary:
			var d: Dictionary = line
			text = str(d.get("text", ""))
			color = d.get("color", Color(0, 0, 0, 0))
			px = int(d.get("base_px", base_px))
		else:
			text = str(line)
		var lbl: Label = make_body_line(host, text, UITextStandard.Role.SUBTITLE, color,
			px, centred)
		if centred:
			_centred_lines.append(lbl)

	if not centred:
		# Push the lines to the top of the column; the spare height belongs to nothing here.
		var spacer: Control = Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(spacer)
