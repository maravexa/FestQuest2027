## ProfileCreatorOverlay — the full-screen "name yourself and pick a faction" prompt that stands
## behind every route into a NEW profile.
##
## Two callers, one prompt:
##   ProfileBar        — the first run, when no profile exists yet. Not cancellable: the game has
##                       nothing to fall back to, so the only way out is to create one.
##   ProfileManagerScreen — "New Profile", adding an account beside the ones already saved. Here a
##                       Cancel button is offered, since backing out simply leaves the roster as is.
##
## Set `allow_cancel` before adding it to the tree. It emits exactly one of `created(username)` /
## `canceled` and then leaves itself on screen — the host frees it, because only the host knows what
## should be showing afterwards.
##
## Creating the profile itself is the HOST's job (ProfileMgr.create_profile), not this overlay's:
## the two callers want different things to happen next (close the splash vs. rebuild the roster),
## and keeping the side effect out of here means the prompt can be shown speculatively.
class_name ProfileCreatorOverlay
extends Control

## The player confirmed. Carries the trimmed username and the starter deck they picked; the host
## passes both straight to ProfileMgr.create_profile.
signal created(username: String, starter_deck_path: String)
## The player backed out (only reachable while allow_cancel is true).
signal canceled

## Directory of the S25 faction starter decks, resolved by naming convention (see _starter_deck_path).
const STARTER_DECK_DIR: String = "res://shared/data/decks/s25_starter_decks/"

## Whether a Cancel button is shown. False (the default) is the first-run case: there is no profile
## to return to, so the prompt cannot be dismissed.
var allow_cancel: bool = false

## Heading and blurb. Overridable so "Welcome, Challenger" can become "New Profile" when this is
## opened from the Profile Manager rather than at first run.
var heading: String = "Welcome, Challenger"
var blurb: String = ("Create your profile. Your username saves your unlocked cards, "
	+ "custom decks, custom cards, and doubloons.")

var _name_edit: LineEdit = null
var _status: Label = null
var _confirm: Button = null
var _deck_buttons: Array[Button] = []
var _starter_guilds: Array[int] = []
var _selected: int = -1

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	_build_ui()
	_name_edit.grab_focus()

## Escape cancels, but only when cancelling is allowed — at first run the key is swallowed so it
## cannot drop through to the menu underneath and leave the player looking at a profile-less game.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if allow_cancel:
		canceled.emit()

func _build_ui() -> void:
	# Opaque backdrop so nothing behind the prompt shows through.
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# Margin frame insets the content from the screen edges at any resolution.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 56)
	add_child(margin)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	margin.add_child(content)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, heading, 56)
	content.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = blurb
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(subtitle)

	var name_label: Label = Label.new()
	name_label.text = "Username"
	name_label.add_theme_font_size_override("font_size", 28)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(name_label)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Enter a username"
	_name_edit.max_length = 24
	_name_edit.add_theme_font_size_override("font_size", 28)
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_confirm())
	content.add_child(_name_edit)

	var deck_label: Label = Label.new()
	deck_label.text = "Choose your faction"
	deck_label.add_theme_font_size_override("font_size", 28)
	deck_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(deck_label)

	# The faction grid takes all remaining vertical space; the buttons expand to fill it.
	var deck_grid: GridContainer = GridContainer.new()
	deck_grid.columns = 3
	deck_grid.add_theme_constant_override("h_separation", 16)
	deck_grid.add_theme_constant_override("v_separation", 16)
	deck_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(deck_grid)

	# One colored button per S25 guild; picking one seeds that guild's starter deck.
	_starter_guilds = _s25_guilds()
	for i: int in _starter_guilds.size():
		var btn: Button = _build_faction_button(_starter_guilds[i])
		var idx: int = i
		btn.pressed.connect(func() -> void:
			_selected = idx
			for j: int in _deck_buttons.size():
				_deck_buttons[j].button_pressed = (j == idx)
			_refresh_confirm())
		_deck_buttons.append(btn)
		deck_grid.add_child(btn)

	# Confirm sits above the status line; Cancel (when offered) shares its row to its left.
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	action_row.add_theme_constant_override("separation", 24)
	content.add_child(action_row)

	if allow_cancel:
		var cancel: Button = Button.new()
		cancel.text = "Cancel"
		MenuStyle.style_menu_button(cancel, 30, 240, 64)
		MenuStyle.style_exit_button(cancel)
		cancel.pressed.connect(func() -> void: canceled.emit())
		action_row.add_child(cancel)

	_confirm = Button.new()
	_confirm.text = "Start Playing"
	MenuStyle.style_menu_button(_confirm, 30, 360, 64)
	_confirm.disabled = true
	_confirm.pressed.connect(_on_confirm)
	action_row.add_child(_confirm)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 22)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_color_override("font_color", Color("#CCAA33"))
	content.add_child(_status)

## Confirm stays disabled until both answers are in — the button is the only affordance that says
## "a faction is still unpicked", so it must track every edit to either field.
func _refresh_confirm() -> void:
	_confirm.disabled = _name_edit.text.strip_edges().is_empty() or _selected < 0

func _on_confirm() -> void:
	var uname: String = _name_edit.text.strip_edges()
	if uname.is_empty():
		_status.text = "Enter a username first."
		return
	if _selected < 0:
		_status.text = "Pick a faction."
		return
	created.emit(uname, _starter_deck_path(_starter_guilds[_selected]))

## Returns the six S25 guilds, in enum order, for the faction picker.
func _s25_guilds() -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GUILD_SEASON_MAP:
		if Constants.GUILD_SEASON_MAP[guild] == Constants.Season.S25:
			guilds.append(guild)
	return guilds

## Resolves a guild enum to its starter deck path by naming convention
## (e.g. IMPERIAL_LEGION → s25_starter_decks/imperial_legion.tres).
func _starter_deck_path(guild: int) -> String:
	var key: String = Constants.GuildFaction.keys()[guild].to_lower()
	return "%s%s.tres" % [STARTER_DECK_DIR, key]

## Builds a toggle button for one guild — faction name only, painted in the guild's
## own palette. The selected (pressed) state shows the bright faction fill color.
func _build_faction_button(guild: int) -> Button:
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.text = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	btn.add_theme_font_size_override("font_size", 34)
	btn.clip_text = false
	btn.custom_minimum_size = Vector2(220, 96)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, fill)
	var dark: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))

	btn.add_theme_stylebox_override("normal", _faction_stylebox(dark, alt))
	btn.add_theme_stylebox_override("hover", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))
	btn.add_theme_stylebox_override("pressed", _faction_stylebox(fill, Color.WHITE))
	btn.add_theme_stylebox_override("focus", _faction_stylebox(fill.lerp(Color.BLACK, 0.4), alt))
	btn.add_theme_color_override("font_color", alt)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	return btn

## A rounded faction-button stylebox: solid background, contrasting border.
func _faction_stylebox(bg: Color, border: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(8)
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	s.content_margin_left = 16
	s.content_margin_right = 16
	return s
