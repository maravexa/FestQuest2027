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
	# Audio is NOT original work. Every clip under assets/audio/ is third-party CC0 (see
	# THIRD_PARTY_NOTICES.md and assets/audio/LICENSES.md); the author's contribution is
	# implementation — the bus layout, the sound registry and the per-element hookups. Crediting
	# "Music" / "Sound Design" to the author here would claim authorship of other people's work.
	{"department": "Audio", "roles": [
		{"role": "Audio Implementation", "people": ["Mara Vexa"]},
		{"role": "Music (CC0)", "people": ["obscure music", "RandomMind"]},
		{"role": "Sound Design (CC0)", "people": [
			"Kenney", "rubberduck", "Bart Kelsey", "LEGIT Audio", "IgnasD", "faxcorp",
			"Kistol", "qubodup"]},
	]},
	{"department": "Production", "roles": [
		{"role": "Producer", "people": ["Mara Vexa"]},
		{"role": "Quality Assurance", "people": ["Mara Vexa"]},
	]},
	# The S25 Icon roster, credited by the person behind the Icon rather than the card name: every
	# unique first name, alphabetical after the author. Duplicates across guilds (two Rachels, two
	# Julias, …) are credited once; Arch Mage Mara is Mara Vexa, already at the head of the list.
	{"department": "Special Thanks", "roles": [
		{"role": "Iconic Fantasy Fest Friends (Season 25)", "people": [
			"Mara Vexa",
			"Alexis", "Alicia", "Angie", "Appa", "Arty", "Austin", "Cadence", "Cadi",
			"Charlie", "Chef", "Chris", "Christian", "Crispy", "Crissi", "Crow", "Cyd",
			"Daniel", "Elle", "Frankie", "Gem", "GHØT", "Hannah", "Hudson", "Janelle",
			"Jarren", "Jason", "Jenna", "Jess", "Jo", "Julia", "Julie", "Kat",
			"Keen", "Libby", "Liz", "Lucy", "Luke", "Luna", "Luna Starlight", "Matt",
			"Michael", "Michelena", "Mik", "Misha", "Morel", "Natalie", "Neal", "Rachel",
			"Ram", "Rio", "Ruby", "Seth", "Sky", "Squatch", "Stormy", "Taylor",
			"Tony", "Trebor", "Zia", "Zozo",
		]},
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
		# Consumed before the emit: closing this overlay can free it, after which get_viewport()
		# is null. (No confirmation prompt here — this is a self-closing overlay, not a menu.)
		get_viewport().set_input_as_handled()
		back_requested.emit()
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

	# The three sections scroll together — credits run past one screenful. Horizontal scrolling is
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
	content.add_child(_build_licenses_panel())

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

## Third-party notices, rendered from a const rather than read from a file.
##
## THIS MUST STAY A CONST. Both Icons TCG export presets use export_filter="all_resources", and a
## .md is not a Godot resource — assets/audio/LICENSES.md and THIRD_PARTY_NOTICES.md are therefore
## absent from the shipped pack. A build that renders attribution by loading those files would show
## nothing to the only people who need to see it. Keep this in sync with THIRD_PARTY_NOTICES.md.
const LICENSE_NOTICES: Array[Dictionary] = [
	{"title": "Icons & Minions", "body":
		"Copyright (c) 2026 Mara Vexa. Released under the WTFPL v2 —\n" +
		"Do What The Fuck You Want To Public License. You just do what the fuck you want to.\n" +
		"This does not relicense the third-party material below, which keeps its own terms."},
	{"title": "Godot Engine", "body":
		"Copyright (c) 2014-present Godot Engine contributors.\n" +
		"Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.\n" +
		"Licensed under the MIT License. Full engine and third-party licence text is available in\n" +
		"the Godot Engine documentation at godotengine.org/license."},
	# Audio is CC0-ONLY by project policy (see assets/audio/LICENSES.md), so nothing here is a
	# licence condition — it is courtesy. That policy exists precisely so this panel can never
	# become load-bearing: it is the only attribution copy that ships, because
	# export_filter="all_resources" drops .md and the repository licence files never reach a player.
	{"title": "Audio — all placeholder, all CC0 1.0 (public domain dedication)", "body":
		"Music:  \"Rock theme\" by obscure music  ·  \"Medieval: The Bard's Tale\" by RandomMind\n" +
		"UI & interface sounds:  Kenney (kenney.nl) — credit requested, gratefully given\n" +
		"Additional effects:  rubberduck, Bart Kelsey, LEGIT Audio, IgnasD, faxcorp, Kistol, qubodup\n" +
		"Sourced from OpenGameArt.org and kenney.nl. Per-file provenance is recorded in\n" +
		"assets/audio/LICENSES.md in the project repository."},
	{"title": "Character assets", "body":
		"CC0 community assets from the MakeHuman community (makehumancommunity.org), credited\n" +
		"per-asset in shared/data/CREDITS_makehuman.json. Not used by this standalone build."},
]


## Renders LICENSE_NOTICES as a titled block per entry, so the shipped binary carries its own
## attribution rather than pointing at repository files the player does not have.
func _build_licenses_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Licenses & Attribution")
	var content: VBoxContainer = built["content"]
	for notice: Dictionary in LICENSE_NOTICES:
		var box: VBoxContainer = VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		content.add_child(box)

		var title: Label = Label.new()
		title.text = str(notice["title"])
		title.add_theme_font_size_override("font_size", 18)
		title.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(title)

		var body: Label = Label.new()
		body.text = str(notice["body"])
		body.add_theme_font_size_override("font_size", 14)
		body.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(body)

		var spacer: Control = Control.new()
		spacer.custom_minimum_size = Vector2(0, 10)
		content.add_child(spacer)
	return built["panel"]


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
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	return back_btn
