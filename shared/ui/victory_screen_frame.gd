## VictoryScreenFrame — the shared end-of-match screen every mini-game layer draws.
##
## One full-screen five-band layout, so a finished match looks the same whichever layer you finished
## it in:
##
##   ┌──────────────── VICTORY / DEFEAT · subtitle · note line (title band) ────────────────┐
##   │      column 0        │        column 1         │            column 2                 │
##   └──────────────────────── CONTINUE (button band, green) ───────────────────────────────┘
##
## The body columns are EXACT equal shares of the row. That is structural, not incidental: each
## column panel sits inside a plain Control cell, and a Control reports no minimum size for its
## child, so the HBoxContainer splits the row by stretch ratio alone. Parenting the panels straight
## into the HBox would instead hand the widest content (Icons TCG's slot machine reel row) a fatter
## column than its neighbours, because an HBox pays every child's minimum size before it distributes
## what is left.
##
## Subclasses supply CONTENT, never layout:
##   * Icons TCG — PostGameController: quick stats / Spoils of War slot machine / card rewards.
##   * Icons TD, Empire Icon, Icon Brawl — MatchResultOverlay: per-layer stat rows + reward lines.
##
## Every text size comes from a UITextStandard role (docs/TEXT_LEGIBILITY_AUDIT.md), with base_size
## overrides where the full-screen scale wants something larger than the role's authored px. Nothing
## here scales by viewport HEIGHT — under the project's keep_height stretch that is pinned at 1080
## and any factor derived from it is inert. Widths are the only thing measured.
class_name VictoryScreenFrame
extends Control

# ---------------------------------------------------------------------------
# The shared visual language
# ---------------------------------------------------------------------------
## One canonical win/lose pair for every mini-game. Both clear the text contrast floor
## (docs/TEXT_LEGIBILITY_AUDIT.md) on the dark backdrop this draws them against.
const WIN_COLOR: Color = Color("#5CE65C")
const LOSE_COLOR: Color = Color("#FF6B6B")

## The largest share of the screen's height the title band may claim before its three lines are
## scaled down to fit. The band is the only band whose content is purely decorative — the columns
## below it hold the things the player came to read, and the action bar holds the thing they have
## to press — so it is the one that yields when the screen is short.
const TITLE_BAND_MAX_RATIO: float = 0.24
## Floor on that scaling, so the result word never becomes illegible in the name of fitting.
const TITLE_MIN_SCALE: float = 0.55

## Gap between the screen edge and the bands.
const SCREEN_MARGIN: int = 24
## Gap between bands, and between columns.
const BAND_GAP: int = 14
## Content margin inside every band/column panel.
const PANEL_PADDING: int = 18

## Authored base px for the VICTORY/DEFEAT word. Runs through Role.DISPLAY as a base_size override,
## so it keeps the role's outline and short-window floor behaviour.
const TITLE_BASE_PX: int = 96
## Authored base px for the line under the result word.
const SUBTITLE_PX: int = 30
## Authored base px for the third title-band line (tournament progress, stars, mode notes).
const NOTE_PX: int = 24
## Authored base px for a column header ("POST GAME REVIEW").
const COLUMN_HEADER_PX: int = 30
## Authored base px for a stat row, and for the header row above it.
const STAT_ROW_PX: int = 24
const STAT_HEAD_PX: int = 18
## Authored base px for an emphasised body line (a reward settlement).
const BODY_LINE_PX: int = 26
## Authored base px for a de-emphasised body line (an empty state).
const EMPTY_LINE_PX: int = 20

## Action bar buttons are deliberately three times an ordinary 36 px button, all-caps, and the
## primary one is green: it is the only control the player has to press.
const ACTION_HEIGHT: int = 108
const ACTION_MIN_WIDTH: int = 320
const ACTION_FONT_PX: int = 34
const ACTION_PRIMARY: Color = Color("#2E7D32")
const ACTION_PRIMARY_HOVER: Color = Color("#3FA845")
const ACTION_PRIMARY_PRESSED: Color = Color("#1E5A21")
const ACTION_PRIMARY_BORDER: Color = Color("#7BD983")
const ACTION_SECONDARY: Color = Color("#2A2A3E")
const ACTION_SECONDARY_HOVER: Color = Color("#3A3A55")
const ACTION_SECONDARY_PRESSED: Color = Color("#1C1C2A")
const ACTION_SECONDARY_BORDER: Color = Color("#6A6A88")

## Panel colours shared by all bands.
const PANEL_BG: Color = Color("#141420")
const PANEL_BORDER: Color = Color("#3A3A55")
const BACKDROP: Color = Color(0.02, 0.02, 0.05, 0.96)

## Column header accents, cycled in order when a caller does not name its own.
const DEFAULT_ACCENTS: Array[Color] = [
	Color("#8FB8FF"), Color("#FFD24A"), Color("#7BD983"), Color("#D89AFF"),
]

# ---------------------------------------------------------------------------
# Frame nodes (read by subclasses; written only through the API below)
# ---------------------------------------------------------------------------
var title_label: Label = null
var subtitle_label: Label = null
## The third title-band line. Hidden until set_note() puts something in it.
var note_label: Label = null
## One content VBox per column, in the order build_frame() was given.
var column_bodies: Array[VBoxContainer] = []
var column_headers: Array[Label] = []
## The bottom band's button row. Populate with add_action().
var button_row: HBoxContainer = null

var _columns_row: HBoxContainer = null
## The title and action bands, kept so the column height budget can be derived from what they
## actually cost rather than from a hardcoded guess.
var _title_band: PanelContainer = null
var _action_band: PanelContainer = null
## Scale currently applied to the three title-band lines by _fit_title_band().
var _title_scale: float = 1.0


func _ready() -> void:
	var win: Window = get_window()
	if win != null and not win.size_changed.is_connected(_frame_resized):
		win.size_changed.connect(_frame_resized)
	_frame_resized()


func _exit_tree() -> void:
	var win: Window = get_window()
	if win != null and win.size_changed.is_connected(_frame_resized):
		win.size_changed.disconnect(_frame_resized)


func _frame_resized() -> void:
	if _columns_row == null:
		return
	# Order matters: the title band is what decides how much height the columns get, so it is
	# fitted BEFORE the subclass sizes anything to column_content_height().
	_fit_title_band()
	_on_frame_resized()


## Override point: the window (and so a column's width) changed. Subclasses that size art to the
## column — reel tiles, reward tiles — recompute here.
func _on_frame_resized() -> void:
	pass


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

## Builds (or rebuilds) the five bands with one column per entry in `column_titles`. `accents`
## optionally names each column header's colour; missing entries fall back to DEFAULT_ACCENTS.
## Safe to call repeatedly — every previous child is dropped first.
func build_frame(column_titles: PackedStringArray, accents: Array[Color] = []) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	column_bodies.clear()
	column_headers.clear()

	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Swallow input: a decided match must not be clickable through.
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Near-opaque backdrop — the screen covers everything, so what is behind it is a texture rather
	# than something the player is still reading.
	var backdrop: PanelContainer = PanelContainer.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop_style: StyleBoxFlat = StyleBoxFlat.new()
	backdrop_style.bg_color = BACKDROP
	backdrop.add_theme_stylebox_override("panel", backdrop_style)
	add_child(backdrop)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, SCREEN_MARGIN)
	add_child(margin)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", BAND_GAP)
	margin.add_child(root)

	_build_title_band(root)

	_columns_row = HBoxContainer.new()
	_columns_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_columns_row.add_theme_constant_override("separation", BAND_GAP)
	root.add_child(_columns_row)
	for i: int in range(column_titles.size()):
		var accent: Color = accents[i] if i < accents.size() else DEFAULT_ACCENTS[i % DEFAULT_ACCENTS.size()]
		column_bodies.append(_build_column(column_titles[i], accent))

	var band: PanelContainer = PanelContainer.new()
	band.add_theme_stylebox_override("panel", band_style())
	root.add_child(band)
	_action_band = band
	button_row = HBoxContainer.new()
	button_row.alignment = BoxContainer.ALIGNMENT_CENTER
	button_row.add_theme_constant_override("separation", BAND_GAP)
	band.add_child(button_row)


func _build_title_band(root: VBoxContainer) -> void:
	var band: PanelContainer = PanelContainer.new()
	band.add_theme_stylebox_override("panel", band_style())
	root.add_child(band)
	_title_band = band

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	band.add_child(vbox)

	title_label = Label.new()
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(title_label, UITextStandard.Role.DISPLAY, {"base_size": TITLE_BASE_PX})
	vbox.add_child(title_label)

	subtitle_label = Label.new()
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.visible = false
	# Ellipsise rather than widen. A Label with neither wrap nor clip reports its whole text as its
	# minimum WIDTH, which on a narrow window (a phone, a small desktop window) forces the title
	# band — and so the whole screen — wider than the viewport and squeezes everything under it.
	subtitle_label.clip_text = true
	subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(subtitle_label, UITextStandard.Role.TITLE, {"base_size": SUBTITLE_PX})
	vbox.add_child(subtitle_label)

	note_label = Label.new()
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.visible = false
	note_label.clip_text = true
	note_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(note_label, UITextStandard.Role.SUBTITLE, {"base_size": NOTE_PX})
	vbox.add_child(note_label)


## One body column. See the class doc for why the panel is wrapped in a plain Control cell.
func _build_column(title: String, accent: Color) -> VBoxContainer:
	var cell: Control = Control.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cell.size_flags_stretch_ratio = 1.0
	_columns_row.add_child(cell)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", band_style(accent))
	panel.clip_contents = true
	cell.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header: Label = Label.new()
	header.text = title
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(header, UITextStandard.Role.TITLE,
		{"context": text_context(), "color": accent, "base_size": COLUMN_HEADER_PX})
	vbox.add_child(header)
	column_headers.append(header)

	vbox.add_child(HSeparator.new())

	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	vbox.add_child(body)
	return body


## Override to route this screen's text through a per-layer UIThemeMgr context (&"tcg_play",
## &"td_play", …). The default is no context — the plain standard look.
func text_context() -> StringName:
	return &""


## The shared band/column stylebox. `accent` (alpha 0 = none) tints the border.
func band_style(accent: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_border_width_all(2)
	style.border_color = PANEL_BORDER if accent.a <= 0.0 else accent.darkened(0.35)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(PANEL_PADDING)
	return style


# ---------------------------------------------------------------------------
# Title band content
# ---------------------------------------------------------------------------

## Sets the result word and its colour. `word` overrides the default VICTORY / DEFEAT.
func set_result(won: bool, word: String = "") -> void:
	title_label.text = word if word != "" else ("VICTORY" if won else "DEFEAT")
	UITextStandard.attach(title_label, UITextStandard.Role.DISPLAY, {
		"context": text_context(),
		"base_size": TITLE_BASE_PX,
		"color": WIN_COLOR if won else LOSE_COLOR,
	})


## The line under the result word. An empty string hides it.
func set_subtitle(text: String) -> void:
	subtitle_label.text = text
	subtitle_label.visible = text != ""


## The third title-band line. An empty string hides it.
func set_note(text: String, color: Color = Color(0, 0, 0, 0)) -> void:
	note_label.text = text
	note_label.visible = text != ""
	var opts: Dictionary = {"context": text_context(), "base_size": NOTE_PX}
	if color.a > 0.0:
		opts["color"] = color
	UITextStandard.attach(note_label, UITextStandard.Role.SUBTITLE, opts)


# ---------------------------------------------------------------------------
# Column content helpers
# ---------------------------------------------------------------------------

## The logical (canvas) width of one column.
##
## The visible rect's WIDTH is the right source and its height is not: under the project's
## keep_height stretch the height is pinned at 1080 (the trap the text standard warns about) while
## the width genuinely tracks the window's aspect.
func column_width() -> float:
	var count: int = maxi(column_bodies.size(), 1)
	var logical_w: float = get_viewport_rect().size.x
	if logical_w <= 0.0:
		return 600.0
	var gaps: float = float(BAND_GAP) * float(count - 1)
	return maxf(240.0, (logical_w - float(SCREEN_MARGIN) * 2.0 - gaps) / float(count))


## The width a column has left for content, once its panel padding is paid.
func column_content_width() -> float:
	return column_width() - float(PANEL_PADDING) * 2.0


## The header row of a stat table: the same cell geometry as make_stat_row(), in the SECTION role.
func make_stat_header(parent: Node, headings: PackedStringArray) -> HBoxContainer:
	return _stat_line(parent, headings, [], UITextStandard.Role.SECTION, STAT_HEAD_PX, false)


## One stat row: the first cell is the row's name (left-aligned, double width), every later cell is
## a value (right-aligned). `colors` optionally tints the value cells — pass one colour per value,
## alpha 0 for "use the role's own colour". Rows share the column's spare height, so a table fills
## its column instead of bunching at the top.
func make_stat_row(parent: Node, cells: PackedStringArray, colors: Array[Color] = []) -> HBoxContainer:
	return _stat_line(parent, cells, colors, UITextStandard.Role.SUBTITLE, STAT_ROW_PX, true)


func _stat_line(parent: Node, cells: PackedStringArray, colors: Array[Color],
		role: UITextStandard.Role, base_px: int, expand: bool) -> HBoxContainer:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand:
		hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 8)
	parent.add_child(hbox)
	for i: int in range(cells.size()):
		var is_name: bool = i == 0
		var color: Color = Color(0, 0, 0, 0)
		if not is_name and (i - 1) < colors.size():
			color = colors[i - 1]
		hbox.add_child(_stat_cell(cells[i], 2.0 if is_name else 1.0,
			HORIZONTAL_ALIGNMENT_LEFT if is_name else HORIZONTAL_ALIGNMENT_RIGHT,
			role, color, base_px))
	return hbox


func _stat_cell(text: String, ratio: float, align: int, role: UITextStandard.Role,
		color: Color, base_px: int) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_stretch_ratio = ratio
	lbl.horizontal_alignment = align
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	var opts: Dictionary = {"context": text_context(), "base_size": base_px}
	if color.a > 0.0:
		opts["color"] = color
	UITextStandard.attach(lbl, role, opts)
	return lbl


## A wrapping line of column body text. Used for reward settlements and empty states.
func make_body_line(parent: Node, text: String, role: UITextStandard.Role,
		color: Color = Color(0, 0, 0, 0), base_px: int = BODY_LINE_PX,
		centered: bool = false) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if centered:
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var opts: Dictionary = {"context": text_context(), "base_size": base_px}
	if color.a > 0.0:
		opts["color"] = color
	UITextStandard.attach(lbl, role, opts)
	parent.add_child(lbl)
	return lbl


# ---------------------------------------------------------------------------
# Action bar
# ---------------------------------------------------------------------------

## Adds a button to the bottom band. `primary` is the green one; there should be exactly one.
## Buttons share the band's width, so a lone Continue spans the whole screen.
func add_action(text: String, primary: bool = true) -> Button:
	var btn: Button = Button.new()
	btn.text = text.to_upper()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(ACTION_MIN_WIDTH, UITouch.button_height(ACTION_HEIGHT))
	_style_action(btn, primary)
	UITextStandard.attach(btn, UITextStandard.Role.TITLE,
		{"context": text_context(), "base_size": ACTION_FONT_PX, "keep_color": true})
	button_row.add_child(btn)
	return btn


## Drops every button from the action bar.
func clear_actions() -> void:
	for child: Node in button_row.get_children():
		button_row.remove_child(child)
		child.queue_free()


func _style_action(btn: Button, primary: bool) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = ACTION_PRIMARY if primary else ACTION_SECONDARY
	normal.set_border_width_all(3)
	normal.border_color = ACTION_PRIMARY_BORDER if primary else ACTION_SECONDARY_BORDER
	normal.set_corner_radius_all(8)
	normal.set_content_margin_all(8)

	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = ACTION_PRIMARY_HOVER if primary else ACTION_SECONDARY_HOVER
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = ACTION_PRIMARY_PRESSED if primary else ACTION_SECONDARY_PRESSED

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(key, Color.WHITE)


## The height one column's BODY actually has to work with, in canvas px.
##
## Derived, not measured: the two fixed bands report a real combined minimum size the moment they
## are built, and the columns row is a SIZE_EXPAND_FILL sibling that gets exactly what is left. So
## this is available before layout has run and cannot start a resize feedback loop, which measuring
## the laid-out body rect and reacting to its `resized` would.
##
## Note this is NOT the viewport-height trap the class doc warns about. The forbidden thing is
## deriving a scale from get_visible_rect().size.y, which keep_height pins at 1080 forever. The
## quantity here genuinely varies: it shrinks whenever the title band grows (a subtitle appears, a
## tournament note appears) or the action bar gets a touch-floored button height.
func column_content_height() -> float:
	var total: float = get_viewport_rect().size.y
	if total <= 0.0:
		return 400.0
	var used: float = float(SCREEN_MARGIN) * 2.0 + float(BAND_GAP) * 2.0
	if _title_band != null:
		used += _title_band.get_combined_minimum_size().y
	if _action_band != null:
		used += _action_band.get_combined_minimum_size().y
	# The column's own chrome above the body: panel padding top+bottom, the header line, the
	# separator under it, and the two VBox gaps around them.
	var chrome: float = float(PANEL_PADDING) * 2.0 + float(COLUMN_HEADER_PX) * 1.35 + 4.0 + 16.0
	return maxf(160.0, total - used - chrome)


## Scales the three title-band lines so the band fits TITLE_BAND_MAX_RATIO of the screen.
##
## Called on every resize. At 1080 with all three lines present the band costs ~239 px against a
## ~259 px budget, so the common case is scale 1.0 and this changes nothing — it only bites on a
## window short enough that the band would otherwise eat the columns' room.
func _fit_title_band() -> void:
	if title_label == null:
		return
	var budget: float = get_viewport_rect().size.y * TITLE_BAND_MAX_RATIO
	if budget <= 0.0:
		return
	# Natural (unscaled) cost of the band: padding, the lines that are visible, and the gaps.
	var natural: float = float(PANEL_PADDING) * 2.0 + float(TITLE_BASE_PX) * 1.3
	if subtitle_label != null and subtitle_label.visible:
		natural += float(SUBTITLE_PX) * 1.3 + 4.0
	if note_label != null and note_label.visible:
		natural += float(NOTE_PX) * 1.3 + 4.0
	var next: float = clampf(budget / natural, TITLE_MIN_SCALE, 1.0)
	if is_equal_approx(next, _title_scale):
		return
	_title_scale = next
	_reattach_title_text()


## Re-applies the three title roles at the current _title_scale. Split out so set_result() and
## set_note(), which re-attach with their own colours, can share the scale.
func _reattach_title_text() -> void:
	var ctx: StringName = text_context()
	UITextStandard.attach(title_label, UITextStandard.Role.DISPLAY, {
		"context": ctx, "base_size": roundi(float(TITLE_BASE_PX) * _title_scale),
		"color": title_label.get_theme_color("font_color"),
	})
	if subtitle_label != null:
		UITextStandard.attach(subtitle_label, UITextStandard.Role.TITLE,
			{"context": ctx, "base_size": roundi(float(SUBTITLE_PX) * _title_scale)})
	if note_label != null:
		var opts: Dictionary = {"context": ctx, "base_size": roundi(float(NOTE_PX) * _title_scale)}
		var col: Color = note_label.get_theme_color("font_color")
		if col.a > 0.0:
			opts["color"] = col
		UITextStandard.attach(note_label, UITextStandard.Role.SUBTITLE, opts)
