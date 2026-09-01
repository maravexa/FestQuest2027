## HelpMenu — the whole Icons 101 hint script, readable on demand instead of only when a lesson
## happens to trigger it.
##
## Every TutorialLevels hint, in authored order, rendered as a page: its title, its body (through
## the same `TutorialPopup.render_body` pass the live popup uses, so element words, stat tokens and
## the {MELEE}/{RANGED}/{SPELL} glyphs are painted identically) and its looping TutorialDemoBoard.
## The tutorial is where these explanations are written; this screen is a second READER over the
## same registry, never a second copy of it — add a hint to a lesson and it appears here.
##
## Layout: a collapsible navigation column on the left listing every page grouped by lesson, the
## page itself on the right, and a footer with ◀ PREV / ▶ NEXT and BACK. LEFT and RIGHT arrow keys
## page through the whole script in order; Escape backs out.
##
## Two hosts open it, and they need different parenting:
##   • The Player Profile's Settings tab adds it as a plain child, like AboutScreen.
##   • The in-match pause menu uses open_for(), which puts it on the host's viewport above
##     PauseOverlay.OVERLAY_Z_INDEX — a match screen raises its own furniture (the hand panel sits
##     at z 10) and the pause menu it is opened from sits at 500.
class_name HelpMenu
extends PanelContainer

## Emitted when the user backs out (BACK button or Escape). The host frees the overlay.
signal back_requested

## Draw order when opened over a live screen through open_for(). Above the pause menu it is opened
## from, matching ThemeEditor's placement.
const OVERLAY_Z_INDEX: int = 1000

## Gold shared with the other profile-screen headings.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
## Width of the navigation column before it is collapsed.
const NAV_WIDTH: float = 320.0

const TITLE_FONT: int = 36
const BODY_FONT: int = 24
const NAV_LESSON_FONT: int = 17
const NAV_ENTRY_FONT: int = 18

## Every hint in the tutorial, flattened in authored order:
## { "lesson": String (poster label), "lesson_index": int, "hint": Dictionary }.
var _pages: Array[Dictionary] = []
var _index: int = 0

var _nav_buttons: Array[Button] = []
var _page_host: Control = null
var _position_label: Label = null
var _prev_button: Button = null
var _next_button: Button = null


## Opens the help reader over `host`'s viewport, above whatever that screen has raised. Returns the
## instance; it frees itself when backed out of.
static func open_for(host: Node) -> HelpMenu:
	var help: HelpMenu = HelpMenu.new()
	help.z_index = OVERLAY_Z_INDEX
	help.back_requested.connect(help.queue_free)
	host.get_viewport().add_child(help)
	return help


## True when there is anything to show. The pause menu is shared by five mini-games and only the
## card game has a hint script, so the Help entry asks this rather than assuming.
static func has_content() -> bool:
	return not collect_pages().is_empty()


## Flattens TutorialLevels into the reading order: lesson 1's hints, then lesson 2's, and so on.
## Static so the button that opens this screen can ask whether it is worth offering without
## building one.
static func collect_pages() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lesson_index: int = 0
	for level: Dictionary in TutorialLevels.LEVELS:
		lesson_index += 1
		for hint: Dictionary in level.get("hints", []):
			out.append({
				"lesson": str(level.get("label", level.get("id", ""))),
				"lesson_index": lesson_index,
				"hint": hint,
			})
	return out


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Opened over a paused match as well as over a menu, so it has to keep running either way.
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_pages = collect_pages()
	_build_ui()
	_show_page(0)


## LEFT / RIGHT page through the script; Escape backs out.
##
## Handled in `_input`, not `_unhandled_input`, and for two separate reasons. Escape: the match
## screen underneath reads Escape in its OWN `_input` (CardBattleController._handle_escape), where
## an open pause menu is the first thing it closes — so a reader opened from that pause menu would
## have dismissed the menu behind it instead of itself. Same seam MiniGameSettingsPopup sits on.
## The arrows: every control here takes FOCUS_NONE (see _flat_nav_button / _footer_button) so the
## focus walker cannot claim them, and taking them here as well keeps the two keys on one path.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		# Consumed before the emit: backing out can free this node, after which get_viewport()
		# is null.
		get_viewport().set_input_as_handled()
		back_requested.emit()
	elif event.is_action_pressed("ui_right"):
		get_viewport().set_input_as_handled()
		_step(1)
	elif event.is_action_pressed("ui_left"):
		get_viewport().set_input_as_handled()
		_step(-1)


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	# No top margin and no heading: this screen is reached from a menu entry that already said
	# "Help", so a 44 px title repeating the word cost a band of vertical space that the hint pages
	# — which are long and scroll — are better off having. The content starts at the top edge.
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)

	var body_row: HBoxContainer = HBoxContainer.new()
	body_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_row.add_theme_constant_override("separation", 16)
	column.add_child(body_row)

	var nav: Control = _build_nav()
	body_row.add_child(nav)
	# Folds the whole column down to a chevron slice, handing the page the width. The nav is a
	# table of contents, not a control the reader needs open while reading.
	CollapsiblePanel.wrap(nav, true)

	_page_host = PanelContainer.new()
	_page_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_host.size_flags_stretch_ratio = 3.0
	_page_host.add_theme_stylebox_override("panel", _section_style())
	body_row.add_child(_page_host)

	column.add_child(_build_footer())


## The table of contents: every page as a row, under its lesson's name.
func _build_nav() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(NAV_WIDTH, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _section_style())

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)

	var last_lesson: int = -1
	for i: int in _pages.size():
		var page: Dictionary = _pages[i]
		if int(page["lesson_index"]) != last_lesson:
			last_lesson = int(page["lesson_index"])
			list.add_child(_nav_lesson_header(last_lesson, str(page["lesson"])))
		var button: Button = _flat_nav_button(str(page["hint"].get("title", "")))
		# bind(i), not a captured loop variable: the callback outlives this iteration.
		button.pressed.connect(_show_page.bind(i))
		list.add_child(button)
		_nav_buttons.append(button)
	return panel


func _nav_lesson_header(number: int, label_text: String) -> Control:
	var header: Label = Label.new()
	header.text = "%d. %s" % [number, label_text.to_upper()]
	header.clip_text = true
	UITextStandard.attach(header, UITextStandard.Role.CAPTION,
		{"base_size": UITouch.font_px(NAV_LESSON_FONT), "color": HIGHLIGHT_GOLD})
	# Air above each lesson block, but not above the first — it would push the list off its own top.
	if not _nav_buttons.is_empty():
		header.custom_minimum_size = Vector2(0, float(UITouch.button_height(34)))
		header.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return header


## One table-of-contents row. FOCUS_NONE so the arrow keys page the reader instead of walking
## focus down this list.
func _flat_nav_button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(0, float(UITouch.button_height(30)))
	button.add_theme_font_size_override("font_size", UITouch.font_px(NAV_ENTRY_FONT))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	return button


func _build_footer() -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)

	var back: Button = _footer_button("BACK", 200)
	MenuStyle.style_exit_button(back)
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(func() -> void: back_requested.emit())
	row.add_child(back)

	var left_gap: Control = Control.new()
	left_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left_gap)

	_prev_button = _footer_button("◀  PREV", 190)
	_prev_button.pressed.connect(_step.bind(-1))
	row.add_child(_prev_button)

	_position_label = Label.new()
	_position_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_position_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_position_label.custom_minimum_size = Vector2(140, 0)
	UITextStandard.attach(_position_label, UITextStandard.Role.CAPTION,
		{"base_size": UITouch.font_px(18), "color": Color(0.82, 0.82, 0.88)})
	row.add_child(_position_label)

	_next_button = _footer_button("NEXT  ▶", 190)
	_next_button.pressed.connect(_step.bind(1))
	row.add_child(_next_button)

	var right_gap: Control = Control.new()
	right_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right_gap)

	# Balances BACK on the left so the pager sits centred rather than shoved right.
	var mirror: Control = Control.new()
	mirror.custom_minimum_size = Vector2(200, 0)
	row.add_child(mirror)
	return row


func _footer_button(text: String, width: int) -> Button:
	var button: Button = Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, UITouch.font_px(20), width, UITouch.button_height(48))
	button.focus_mode = Control.FOCUS_NONE
	return button


## The framed background both columns share.
func _section_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.07, 0.09, 0.92)
	style.border_color = Color(0.30, 0.30, 0.36)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	return style


# ---------------------------------------------------------------------------
# Paging
# ---------------------------------------------------------------------------

## Moves `delta` pages, CLAMPED rather than wrapped: the script is an ordered course, and silently
## looping from the last page back to the first would lose the reader their place in it.
func _step(delta: int) -> void:
	_show_page(_index + delta)


func _show_page(index: int) -> void:
	if _pages.is_empty():
		return
	_index = clampi(index, 0, _pages.size() - 1)
	for i: int in _nav_buttons.size():
		var selected: bool = i == _index
		_nav_buttons[i].add_theme_color_override("font_color",
			HIGHLIGHT_GOLD if selected else Color(0.80, 0.80, 0.86))
	if _position_label != null:
		_position_label.text = "%d / %d" % [_index + 1, _pages.size()]
	if _prev_button != null:
		_prev_button.disabled = _index <= 0
	if _next_button != null:
		_next_button.disabled = _index >= _pages.size() - 1
	_rebuild_page()


## Rebuilds the reading pane for the current page. Torn down and rebuilt rather than repopulated:
## a page's demo board is a running animation bound to one scenario, so the honest way to change
## page is to end that loop and start the next one.
func _rebuild_page() -> void:
	if _page_host == null:
		return
	for child: Node in _page_host.get_children():
		_page_host.remove_child(child)
		child.queue_free()

	var page: Dictionary = _pages[_index]
	var hint: Dictionary = page["hint"]

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_host.add_child(scroll)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	scroll.add_child(column)

	# Which lesson this page came from — the reader arrived here from a list, not from playing it.
	var breadcrumb: Label = Label.new()
	breadcrumb.text = "LESSON %d — %s" % [int(page["lesson_index"]), str(page["lesson"]).to_upper()]
	UITextStandard.attach(breadcrumb, UITextStandard.Role.CAPTION,
		{"base_size": UITouch.font_px(16), "color": Color(0.70, 0.70, 0.78)})
	column.add_child(breadcrumb)

	var title: Label = Label.new()
	title.text = str(hint.get("title", ""))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(title, UITextStandard.Role.TITLE,
		{"base_size": UITouch.font_px(TITLE_FONT), "color": MenuStyle.POPUP_BORDER_GOLD})
	column.add_child(title)

	var body: RichTextLabel = RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", UITouch.font_px(BODY_FONT))
	body.add_theme_font_size_override("bold_font_size", UITouch.font_px(BODY_FONT))
	body.text = TutorialPopup.render_body(str(hint.get("body", "")))
	column.add_child(body)

	var demo_config: Dictionary = hint.get("demo", {})
	if not demo_config.is_empty():
		var demo: TutorialDemoBoard = TutorialDemoBoard.new()
		demo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Parented BEFORE setup: a CardSlot (and the identity square) builds its internals in
		# _ready, so a scenario populated on a detached board writes to nulls.
		column.add_child(demo)
		demo.setup(demo_config)
