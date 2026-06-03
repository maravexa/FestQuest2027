## AboutScreen — the Icons & Minions "About" overlay, opened from the Player Profile's Settings
## tab. It floats on top of the profile screen as a full-screen black panel and is dismissed with
## its own Back button or Escape, emitting `back_requested` so the host frees it.
##
## Two stacked sections inside a vertical scroll:
##   Build Details — the game title and the current build number (read from Constants.BUILD_VERSION
##                   so the single source of truth in Constants stays authoritative).
##   Credits       — a classic, centred video-game credits roll grouped by department, each role
##                   listing the person (or people) who filled it. The whole roll is driven by the
##                   CREDITS data table below: adding a contributor is a one-line edit (append a
##                   name to a role's `people`, or add a new role / department), so the screen grows
##                   naturally as the project gains collaborators.
class_name AboutScreen
extends PanelContainer

## Emitted when the user backs out (Back button or Escape). The host (PlayerProfileController)
## connects this to free the overlay and return to the Settings tab underneath.
signal back_requested

## Gold shared with the rest of the profile screens for section titles and accents.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Red shared by the profile/campaign Back buttons.
const BACK_BUTTON_COLOR: Color = Color("#C0392B")

## Display name of the card game this build belongs to.
const GAME_TITLE: String = "Icons & Minions"

## The credits roll, grouped by department. Each department is { "department": String, "roles":
## Array[Dictionary] }, and each role is { "role": String, "people": Array[String] }. Every role is
## currently filled by the solo author; appending names (or whole roles/departments) here is all it
## takes to expand the roll as others contribute — the renderer fans out automatically.
const CREDITS: Array[Dictionary] = [
	{"department": "Design", "roles": [
		{"role": "Game Director", "people": ["Mara Vexa"]},
		{"role": "Game Design", "people": ["Mara Vexa"]},
		{"role": "Systems Design", "people": ["Mara Vexa"]},
		{"role": "Encounter Design", "people": ["Mara Vexa"]},
		{"role": "Narrative & Writing", "people": ["Mara Vexa"]},
	]},
	{"department": "Programming", "roles": [
		{"role": "Lead Programmer", "people": ["Mara Vexa"]},
		{"role": "Gameplay Programming", "people": ["Mara Vexa"]},
		{"role": "UI Programming", "people": ["Mara Vexa"]},
		{"role": "Tools & Pipeline", "people": ["Mara Vexa"]},
	]},
	{"department": "Art", "roles": [
		{"role": "Art Director", "people": ["Mara Vexa"]},
		{"role": "Card Art", "people": ["Mara Vexa"]},
		{"role": "UI / UX Art", "people": ["Mara Vexa"]},
		{"role": "Concept Art", "people": ["Mara Vexa"]},
	]},
	{"department": "Audio", "roles": [
		{"role": "Audio Director", "people": ["Mara Vexa"]},
		{"role": "Music", "people": ["Mara Vexa"]},
		{"role": "Sound Design", "people": ["Mara Vexa"]},
	]},
	{"department": "Production", "roles": [
		{"role": "Producer", "people": ["Mara Vexa"]},
		{"role": "Quality Assurance", "people": ["Mara Vexa"]},
	]},
	{"department": "Special Thanks", "roles": [
		{"role": "Special Thanks", "people": ["Mara Vexa"]},
	]},
]

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	# Identical top bar to the profile screen, but it must NOT navigate anywhere from here.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	add_child(bar)

## Escape backs out exactly like the Back button, consuming the event so it does not bubble down to
## the Player Profile underneath (which would otherwise close the whole profile). Q/E are swallowed
## too so the tab paging beneath the overlay stays put while About is open.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		back_requested.emit()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_left") or event.is_action_pressed("cybergirl_tab_right"):
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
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

	# Centred screen heading.
	var heading: Label = Label.new()
	MenuStyle.style_heading(heading, "About", 44)
	heading.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	column.add_child(heading)

	# The two sections scroll together — credits run past one screenful. Horizontal scrolling is
	# disabled so the inner column is stretched to the screen width (no side spill).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 24)
	scroll.add_child(content)

	content.add_child(_build_build_details_panel())
	content.add_child(_build_credits_panel())

	# Bottom bar: a Campaign-style Back button pinned far right.
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	column.add_child(bottom_bar)
	var pusher: Control = Control.new()
	pusher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(pusher)
	bottom_bar.add_child(_make_back_button())

# ---------------------------------------------------------------------------
# Build Details — game title + current build number
# ---------------------------------------------------------------------------

func _build_build_details_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Build Details")
	var content: VBoxContainer = built["content"]

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(grid)

	_add_detail_row(grid, "Game", GAME_TITLE)
	_add_detail_row(grid, "Build", Constants.BUILD_VERSION)

	return built["panel"]

## Appends a label/value pair as one row of the build-details grid (label left, value right).
func _add_detail_row(grid: GridContainer, label_text: String, value_text: String) -> void:
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.add_theme_font_size_override("font_size", 30)
	name_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	grid.add_child(name_lbl)

	var value_lbl: Label = Label.new()
	value_lbl.text = value_text
	value_lbl.add_theme_font_size_override("font_size", 30)
	value_lbl.add_theme_color_override("font_color", Color.WHITE)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(value_lbl)

# ---------------------------------------------------------------------------
# Credits — classic centred roll grouped by department
# ---------------------------------------------------------------------------

func _build_credits_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Credits")
	var content: VBoxContainer = built["content"]

	# Each department: a centred department heading over its centred role/person entries.
	for department: Dictionary in CREDITS:
		var dept_box: VBoxContainer = VBoxContainer.new()
		dept_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dept_box.add_theme_constant_override("separation", 10)

		var dept_lbl: Label = Label.new()
		dept_lbl.text = str(department["department"]).to_upper()
		dept_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dept_lbl.add_theme_font_size_override("font_size", 28)
		dept_lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
		dept_lbl.add_theme_constant_override("outline_size", 3)
		dept_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		dept_box.add_child(dept_lbl)

		for role: Dictionary in department["roles"]:
			dept_box.add_child(_make_credit_entry(str(role["role"]), role["people"]))

		content.add_child(dept_box)

	return built["panel"]

## One credit entry: a small dim role label centred over the larger white name(s) below it, in the
## classic film/game-credits stacked style. Multiple people each get their own centred line, so a
## role shared by future contributors fans out without any layout change.
func _make_credit_entry(role: String, people: Array) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)

	var role_lbl: Label = Label.new()
	role_lbl.text = role
	role_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	role_lbl.add_theme_font_size_override("font_size", 20)
	role_lbl.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	box.add_child(role_lbl)

	for person: Variant in people:
		var name_lbl: Label = Label.new()
		name_lbl.text = str(person)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 26)
		name_lbl.add_theme_color_override("font_color", Color.WHITE)
		box.add_child(name_lbl)

	return box

# ---------------------------------------------------------------------------
# Shared chrome (mirrors the Player Profile's bordered panel + Back button)
# ---------------------------------------------------------------------------

## Builds a bordered panel with a gold title, returning {"panel": PanelContainer, "content":
## VBoxContainer} so callers can append into the content column below the title. Mirrors the
## Player Profile's panel styling so the About screen reads as part of the same family.
func _build_titled_panel(title_text: String) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	var header: Label = Label.new()
	header.text = title_text
	header.add_theme_font_size_override("font_size", 36)
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	content.add_child(header)

	return {"panel": panel, "content": content}

func _make_back_button() -> Button:
	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 220, 50)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (back_btn.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.border_color = BACK_BUTTON_COLOR.lightened(0.25) if state == "hover" else BACK_BUTTON_COLOR
		back_btn.add_theme_stylebox_override(state, style)
	back_btn.add_theme_color_override("font_color", BACK_BUTTON_COLOR.lightened(0.2))
	back_btn.add_theme_color_override("font_hover_color", BACK_BUTTON_COLOR.lightened(0.4))
	back_btn.add_theme_color_override("font_pressed_color", BACK_BUTTON_COLOR)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	return back_btn
