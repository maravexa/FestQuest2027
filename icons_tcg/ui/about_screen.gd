## AboutScreen — the shared "About" overlay, opened from the Player Profile's Settings tab of EVERY
## mini-game layer (and from the FestQuest title screen's Credits button). It floats on top of its
## host as a full-screen black panel and is dismissed with its own Back button or Escape, emitting
## `back_requested` so the host frees it.
##
## Two stacked sections inside a vertical scroll:
##   Build Details — the game title and the current build number. The TITLE is per-layer: one screen
##                   serves five mini-games, so it names whichever layer opened it (see
##                   `game_context` / `game_title`). The BUILD NUMBER is not — Constants.BUILD_VERSION
##                   is one number for the whole binary, because the layers ship as one binary.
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

## Build only the credits roll, with no ProfileBar and no About heading — see open_credits_for().
## Must be set BEFORE the screen enters the tree, since _ready() builds off it.
var credits_only: bool = false

## Draw order when floated over a live match by open_credits_for(). It opens FROM the pause menu, so
## it has to land ABOVE PauseOverlay.OVERLAY_Z_INDEX (500) — the same 1000 HelpMenu and ThemeEditor
## use for exactly that reason. At 200 it drew behind the menu that opened it.
const CREDITS_OVERLAY_Z_INDEX: int = 1000

## Gold shared with the rest of the profile screens for section titles and accents.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Minimum comfortable width for ONE credits column, in pixels. The grid fits as many columns as it
## can give this much width to, so the roll is three columns on a desktop, two in a narrow window and
## one on a phone-shaped viewport — derived from the actual width rather than hard-coded breakpoints.
const CREDITS_MIN_COLUMN_WIDTH: int = 300
## Never more than this many columns however wide the screen gets: past three the department cards
## flatten into short wide strips and the roll stops reading as a credits list.
const CREDITS_MAX_COLUMNS: int = 3
## Font size for names in a full-width department's newspaper columns. Slightly under the 26 the
## grid cards use, because a full-width card carries the whole roster rather than a role's two or
## three people.
const WIDE_NAME_FONT_SIZE: int = 24

## The credits grid, kept so the resize handler can recompute its column count.
var _credits_grid: GridContainer = null
## Full-width departments' name containers, kept so the same resize handler can re-slice them into
## the SAME number of columns the grid is using. Each entry is
## {"host": HBoxContainer, "people": Array} — see _rebuild_wide_name_columns.
var _wide_name_blocks: Array[Dictionary] = []
## Column count the wide blocks were last built at; the rebuild is skipped when it has not moved.
var _wide_columns_applied: int = 0

## Red shared by the profile/campaign Back buttons.

## Title used when `game_context` names a layer with no entry in DevCheats.GAME_NAMES — the card
## game, which is the layer this screen was originally written for.
const GAME_TITLE_FALLBACK: String = "Icons & Minions"

## The mini-game layer this About screen was opened from, naming the Build Details "Game" row. One
## screen serves all five layers, so it has to be told which one it is showing. DevCheats.Game is
## reused as the layer identity because it is the one every shared screen already carries (ProfileBar,
## CombatLogController, UnifiedMods, DevConsoleController) — a second parallel enum would be a second
## thing to keep in sync. Set it BEFORE add_child: the panel is built in _ready.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## Explicit title, for a host that is NOT a mini-game layer. The FestQuest title screen opens this
## same credits roll with no layer active, and naming a card game there would be wrong; it passes the
## project name instead. Empty (the default) resolves the title from `game_context`.
var game_title: String = ""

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
	{"department": "Special Thanks", "full_width": true, "roles": [
		{"role": "Iconic Fantasy Fest Friends (Season 25)", "people": [
			"Mara Vexa",
			"Alexis", "Alicia", "Angie", "Appa", "Arty", "Austin",
			"Cadence Murkwater", "Charlie", "Chef", "Chris", "Christian", "Crispy",
			"Crissi", "Crow", "Cyd", "Daniel", "Elle", "Empress Rachel",
			"Frankie", "Gemini Furr [Gem-Gem]", "GHØT", "Hannah", "Hudson", "Janelle",
			"Jason", "Jenna", "Jerren", "Jessica Starlight", "Jo", "Julia",
			"Julie", "Kat", "Keen", "Libby", "Liz", "Lucy Furr",
			"Luke", "Luna", "Luna Starlight", "Matt", "Michael", "Michelena",
			"Mik", "Misha", "Morel", "Natalie", "Natalie M", "Neal",
			"Ram", "Rio", "Ruby Rose", "Sasquatch", "Seth", "Sky",
			"Stormy Lefloof", "Taylor", "Tony", "Trebor", "Zia", "Zoe Furr [Zozo]",
		]},
	]},
]

## Opens JUST the credits roll over `host`'s viewport — no ProfileBar, no About heading, no Version
## or Licenses panels. Used by the in-match pause menu, where the full About screen would be wrong:
## a ProfileBar mid-match offers DECK and SHOP chips that navigate away from a game in progress, and
## the player asked for the credits, not for the screen that contains them.
##
## Mirrors HelpMenu.open_for: returns the instance, which frees itself when backed out of.
## `game_context` is deliberately not set: it exists to give the ProfileBar the host layer's Theme
## Editor identity, and this mode builds no ProfileBar.
static func open_credits_for(host: Node) -> AboutScreen:
	var screen: AboutScreen = AboutScreen.new()
	screen.credits_only = true
	screen.z_index = CREDITS_OVERLAY_Z_INDEX
	# The host that opens this has paused the scene tree, so without ALWAYS the screen never
	# processes: Esc would not close it and the ✕ would not click. Same as HelpMenu.
	screen.process_mode = Node.PROCESS_MODE_ALWAYS
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.back_requested.connect(screen.queue_free)
	host.get_viewport().add_child(screen)
	return screen


func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	if credits_only:
		# No ProfileBar in this mode — but there still has to be a way out for a player who is not
		# going to guess at Esc, so the same red ✕ every other screen uses is floated in the corner.
		ExitButton.make_floating(self, func() -> void: back_requested.emit())
		return
	# Identical top bar to the profile screen, but it must NOT navigate anywhere from here. It gets
	# the same layer identity this screen was opened with, so the bar picks up the host layer's Theme
	# Editor context instead of always painting itself as the card game's.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	bar.game_context = game_context
	# The bar's red ✕ is this screen's back control (there is no bottom bar) — see ExitButton.
	bar.exit_action = func() -> void: back_requested.emit()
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
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay — which
	# credits_only does not have, so it reclaims that band.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 40 if credits_only else 150)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	margin.add_child(column)

	# Centred screen heading. credits_only skips it: that mode is reached from a button that already
	# said "Credits", and the panel it builds carries its own title.
	if not credits_only:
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

	if not credits_only:
		content.add_child(_build_build_details_panel())
	content.add_child(_build_credits_panel())
	if not credits_only:
		content.add_child(_build_licenses_panel())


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

	_add_detail_row(grid, "Game", _resolve_game_title())
	_add_detail_row(grid, "Build", Constants.BUILD_VERSION)

	return built["panel"]

## The name for the "Game" row: the host's explicit override if it set one, otherwise the display
## name of the mini-game layer that opened this screen. Deliberately NOT applied to the build number
## beside it — every layer ships in the same binary off the same Constants.BUILD_VERSION, so a
## per-layer version would be inventing a distinction that does not exist.
func _resolve_game_title() -> String:
	if not game_title.strip_edges().is_empty():
		return game_title
	return String(DevCheats.GAME_NAMES.get(game_context, GAME_TITLE_FALLBACK))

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
	# The one third-party item here with a real licence CONDITION rather than a courtesy: OFL 1.1
	# requires the notice to travel with the font, and .md/LICENSE files never reach a player because
	# export_filter="all_resources" drops them. So this panel is where it has to be.
	{"title": "UI symbol fonts — Noto, SIL Open Font License 1.1", "body":
		"Copyright (c) The Noto Project Authors (github.com/notofonts).\n" +
		"assets/fonts/fq_symbols_*.ttf are subsets of Noto Sans Math, Noto Sans Symbols and Noto\n" +
		"Sans Symbols 2, carrying only the arrows, geometric shapes and check marks this UI draws\n" +
		"that the default typeface lacks. Licensed under the SIL Open Font License, Version 1.1 —\n" +
		"full text at scripts.sil.org/OFL and in assets/fonts/LICENSE in the project repository."},
	{"title": "Icon Brawl animations — CC0 1.0 Universal", "body":
		"In builds with Icon Brawl, combat uses clips by Quaternius from the Universal Animation Library, " +
		"Universal Animation Library 2, and Ultimate Animated Character Pack (quaternius.com). " +
		"The Brawl clip cuts and accent keyframes are CC0 1.0 Universal."},
	{"title": "Character assets", "body":
		"CC0 community assets from the MakeHuman community (makehumancommunity.org), credited\n" +
		"per-asset in shared/data/CREDITS_makehuman.json. Not used by this standalone build."},
]


## Renders LICENSE_NOTICES as a titled block per entry, so the shipped binary carries its own
## attribution rather than pointing at repository files the player does not have.
func _build_licenses_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Licenses & Attribution")
	var content: VBoxContainer = built["content"]
	var notices := LICENSE_NOTICES.duplicate()
	if not BuildProfile.is_tcg_only() and not BuildProfile.is_icons_mini() and FileAccess.file_exists("res://ff27/data/rochester/rochester.gis.gz"):
		notices.append({"title": "Rochester GIS — full FestQuest only", "body":
			"USGS 3DEP elevation data (public domain) and NYS ITS Streets centerlines (CC0 1.0). " +
			"The game resamples the terrain and interprets the roads with estimated bridge decks. " +
			"Building placement uses Microsoft Global ML Building Footprints (CDLA-Permissive 2.0). " +
			"Data license: https://cdla.dev/permissive-2-0/"})
		notices.append({"title": "Rochester stop-control data", "body":
			"© OpenStreetMap contributors, https://www.openstreetmap.org/copyright. " +
			"Adapted stop data is under the Open Database License 1.0: " +
			"https://opendatacommons.org/licenses/odbl/1-0/. See the matching source extract and data notice in the release archive."})
		notices.append({"title": "Rochester surfaces — full FestQuest only", "body":
			"Concrete Pavement 02, Leafy Grass and Dirt by Charlotte Baglioni / Poly Haven (CC0 1.0). " +
			"Source: https://polyhaven.com/license"})
	for notice: Dictionary in notices:
		var box: VBoxContainer = VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		content.add_child(box)

		var title: Label = Label.new()
		title.text = str(notice["title"])
		title.add_theme_font_size_override("font_size", UITouch.font_px(18))
		title.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(title)

		var body: Label = Label.new()
		body.text = str(notice["body"])
		UITextStandard.attach(body, UITextStandard.Role.BODY,
			{"base_size": 14, "color": Color(0.78, 0.78, 0.84)})
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(body)

		var spacer: Control = Control.new()
		spacer.custom_minimum_size = Vector2(0, 10)
		content.add_child(spacer)
	return built["panel"]


func _build_credits_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Credits")
	var content: VBoxContainer = built["content"]
	_wide_name_blocks.clear()
	_wide_columns_applied = 0

	# Ordinary departments are independent cards in a responsive grid rather than one tall column.
	# The column count is recomputed from the grid's own width on every resize (see
	# _refresh_credits_columns), so one scene reads correctly from a narrow viewport up to a desktop.
	_credits_grid = GridContainer.new()
	_credits_grid.columns = CREDITS_MAX_COLUMNS
	_credits_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credits_grid.add_theme_constant_override("h_separation", 16)
	_credits_grid.add_theme_constant_override("v_separation", 16)
	_credits_grid.resized.connect(_refresh_credits_columns)
	content.add_child(_credits_grid)

	# A department marked full_width sits BELOW the grid at the full panel width instead of taking
	# one grid cell. Special Thanks is the whole S25 roster: in a third-width cell it is either sixty
	# rows tall or an unreadable run of wrapped names, and neither is a credits roll.
	var wide: Array[Dictionary] = []
	for department: Dictionary in CREDITS:
		if bool(department.get("full_width", false)):
			wide.append(department)
		else:
			_credits_grid.add_child(_build_department_card(department))
	for department: Dictionary in wide:
		content.add_child(_build_wide_department_card(department))

	_refresh_credits_columns()
	return built["panel"]

## Fits as many CREDITS_MIN_COLUMN_WIDTH-wide columns as the grid's current width allows, capped at
## CREDITS_MAX_COLUMNS and floored at 1, then re-slices every full-width department to match. Driven
## by the grid's own `resized` signal, so it follows a window resize, a viewport change or the scroll
## bar appearing — no polling, no breakpoint table.
##
## Assigning `columns` re-lays-out the grid and therefore re-fires `resized`; the equality guards are
## what stop that being an infinite loop (the width read back is unchanged, so the second pass
## computes the same count and changes nothing).
func _refresh_credits_columns() -> void:
	if _credits_grid == null or not is_instance_valid(_credits_grid):
		return
	var available: float = _credits_grid.size.x
	if available <= 0.0:
		return
	# n columns occupy n*MIN + (n-1)*gap, so the largest n that fits is (width + gap) / (MIN + gap).
	var gap: int = _credits_grid.get_theme_constant("h_separation")
	var fits: int = int((available + float(gap)) / float(CREDITS_MIN_COLUMN_WIDTH + gap))
	var columns: int = clampi(fits, 1, CREDITS_MAX_COLUMNS)
	if columns != _credits_grid.columns:
		_credits_grid.columns = columns
	_rebuild_wide_name_columns(columns)

## Re-slices every full-width department's name list into `columns` newspaper columns — one name per
## line, split so the block is a third the height at three columns and full length at one.
##
## Column-major on purpose: the roster is alphabetical, so a reader scans DOWN a column and then
## across, exactly like a printed credits list. A GridContainer would fill row-major and scatter the
## alphabet across the row instead, which is why this builds explicit VBox columns.
func _rebuild_wide_name_columns(columns: int) -> void:
	if columns == _wide_columns_applied:
		return
	_wide_columns_applied = columns
	for block: Dictionary in _wide_name_blocks:
		var host: HBoxContainer = block["host"]
		if not is_instance_valid(host):
			continue
		for child: Node in host.get_children():
			host.remove_child(child)
			child.queue_free()
		var people: Array = block["people"]
		# ceil() so the last column is the SHORT one; floor would need an extra column to fit.
		var per_column: int = int(ceil(float(people.size()) / float(columns)))
		for c: int in range(columns):
			var column: VBoxContainer = VBoxContainer.new()
			column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			column.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			column.add_theme_constant_override("separation", 2)
			for i: int in range(c * per_column, mini((c + 1) * per_column, people.size())):
				column.add_child(_make_person_label(str(people[i]), WIDE_NAME_FONT_SIZE))
			host.add_child(column)

## A full-width department: the same card chrome as a grid card, but its roles' names are laid out in
## newspaper columns that track the grid's column count (see _rebuild_wide_name_columns).
func _build_wide_department_card(department: Dictionary) -> Control:
	var built: Dictionary = _make_department_shell(department)
	var box: VBoxContainer = built["content"]

	for role: Dictionary in department["roles"]:
		var entry: VBoxContainer = VBoxContainer.new()
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_theme_constant_override("separation", 6)
		entry.add_child(_make_role_label(str(role["role"])))

		var host: HBoxContainer = HBoxContainer.new()
		host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		host.add_theme_constant_override("separation", 24)
		entry.add_child(host)
		# Registered before the first _refresh_credits_columns fills it.
		_wide_name_blocks.append({"host": host, "people": role["people"]})
		box.add_child(entry)

	return built["card"]

## One department as a self-contained card: a gold heading over its role entries in its own bordered
## panel, so the grid reads as a set of components rather than columns of floating text.
func _build_department_card(department: Dictionary) -> Control:
	var built: Dictionary = _make_department_shell(department)
	var box: VBoxContainer = built["content"]
	for role: Dictionary in department["roles"]:
		box.add_child(_make_credit_entry(str(role["role"]), role["people"]))
	return built["card"]

## The shared card chrome + gold department heading, returning {"card": PanelContainer,
## "content": VBoxContainer}. Both the grid cards and the full-width cards use it so a department
## looks identical whichever layout it lands in.
func _make_department_shell(department: Dictionary) -> Dictionary:
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Top-aligned: a short card (Production) must not stretch to the height of a tall one merely
	# because they share a grid row.
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.11, 0.16)
	style.border_color = Color(0.32, 0.32, 0.42, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(14)
	card.add_theme_stylebox_override("panel", style)

	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)

	var dept_lbl: Label = Label.new()
	dept_lbl.text = str(department["department"]).to_upper()
	dept_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Wrap rather than clip: a long department name in a one-column layout must stay readable.
	dept_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dept_lbl.add_theme_font_size_override("font_size", 26)
	dept_lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	dept_lbl.add_theme_constant_override("outline_size", 3)
	dept_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	box.add_child(dept_lbl)

	return {"card": card, "content": box}

## One credit entry: a small dim role label centred over the name(s) below it, one per line, in the
## classic film/game-credits stacked style.
func _make_credit_entry(role: String, people: Array) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	box.add_child(_make_role_label(role))
	for person: Variant in people:
		var name_lbl: Label = _make_person_label(str(person), 26)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(name_lbl)
	return box

## The small dim label naming a role, above its people.
func _make_role_label(role: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = role
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", UITouch.font_px(20))
	lbl.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	return lbl

## One contributor's name, styled for the roll.
func _make_person_label(person: String, font_size: int) -> Label:
	var lbl: Label = Label.new()
	lbl.text = person
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	return lbl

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

