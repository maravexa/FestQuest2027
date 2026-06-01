## ProfileBar — the Icons & Minions title-screen top bar, shared by every splash-style
## screen (the main menu and the Campaign menu). It floats the username + profile picture
## on the left and the doubloon counter (a dev editor button) on the right, and owns all of
## the bar's modal flows: first-run profile creation, the profile dropdown, the (unlocked-
## card-gated) picture picker, account deletion, and the dev doubloon editor.
##
## Instance it in code (`add_child(ProfileBar.new())`) on top of a full-rect screen; it is a
## full-rect overlay that ignores mouse input except on the bar widgets and its own modals,
## so the menu underneath stays clickable.
class_name ProfileBar
extends Control

## First-run faction choices map each S25 guild to its COMMON default deck. The guild
## list is derived from GUILD_SEASON_MAP (Season.S25 entries) and each deck path is
## resolved by convention, so there is no hand-maintained name/path table to drift.
const COMMON_DECK_DIR: String = "res://shared/data/decks/default_decks/"

## The deck builder scene the Shop button opens (on its Shop tab).
const DECK_BUILDER_PATH: String = "res://icons_tcg/scenes/deck_builder.tscn"

## Username text colour: light grey at rest, gold while the profile row is hovered.
const USERNAME_COLOR: Color = Color(0.8, 0.8, 0.82)
## Gold used for the Shop button and the profile-row hover highlight.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
## Brighter gold used for the lit/hover state of the Shop button and profile row.
const HIGHLIGHT_GOLD_BRIGHT: Color = Color("#FFE89A")
## Profile picture frame border colour at rest (gold on hover).
const PIC_FRAME_BORDER: Color = Color(0.5, 0.5, 0.6, 0.9)

## Grey used for the bar's bottom border, matching the other grey UI borders (menu
## buttons / modal panels).
const BAR_BORDER_COLOR: Color = Color(0.4, 0.4, 0.5, 0.9)

## Y extent of the bar (offset_top + custom height) — the bottom border rule is drawn
## across the full screen width at this height to underline the bar.
const BAR_BOTTOM: float = 134.0

## Font size of the Shop button's "SHOP" title. The doubloon coin and count are sized to
## half this so they read as noticeably smaller and sit on the title's baseline.
const SHOP_FONT_SIZE: int = 48

## Top-bar widgets (built in code).
var _profile_row: HBoxContainer = null
var _profile_pic: TextureRect = null
var _profile_pic_frame: PanelContainer = null
var _profile_name_label: Label = null
## The Shop button (right side) and the parts of its label whose colour reacts to hover.
## It is a clickable PanelContainer (rather than a Button) so it sizes to its mixed content
## — the "SHOP" text, a coin circle, and the doubloon count — and manages its own hover.
var _shop_button: PanelContainer = null
var _shop_label: Label = null
var _doubloon_count_label: Label = null

## Modal overlays (built on demand).
var _first_run_overlay: Control = null
var _picture_picker: Control = null
var _doubloon_editor: Control = null
var _player_stats: Control = null
## The deck builder opened by the Shop button (full-screen overlay above the menu).
var _shop_overlay: Control = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bar()

	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)
	ProfileMgr.profile_created.connect(_on_profile_changed)
	ProfileMgr.profile_deleted.connect(_on_profile_deleted)
	ProfileMgr.profile_picture_changed.connect(_on_profile_picture_changed)

	_refresh_top_bar()

## Shows the first-run profile prompt if no profile exists yet. Call this from the host
## screen's _ready() (only the main menu should drive first-run).
func check_first_run() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()

# ---------------------------------------------------------------------------
# Bar construction (profile left, doubloon counter right) — sized 3× tall
# ---------------------------------------------------------------------------

func _build_bar() -> void:
	# A full-width rule under the bar: a transparent panel that draws only a bottom border
	# in the shared grey. Added first (and mouse-transparent) so it sits behind the bar
	# widgets and never intercepts clicks.
	var border_line: Panel = Panel.new()
	border_line.anchor_left = 0.0
	border_line.anchor_right = 1.0
	border_line.anchor_top = 0.0
	border_line.anchor_bottom = 0.0
	border_line.offset_top = 0.0
	border_line.offset_bottom = BAR_BOTTOM
	border_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border_style: StyleBoxFlat = StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0)
	border_style.border_color = BAR_BORDER_COLOR
	border_style.border_width_bottom = 2
	border_line.add_theme_stylebox_override("panel", border_style)
	add_child(border_line)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 16.0
	bar.offset_right = -16.0
	bar.offset_top = 14.0
	bar.custom_minimum_size = Vector2(0, 120)
	bar.add_theme_constant_override("separation", 24)
	add_child(bar)

	# --- Left: profile picture + username (a clickable row → profile dropdown) ---
	_profile_row = HBoxContainer.new()
	_profile_row.add_theme_constant_override("separation", 20)
	_profile_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_row.tooltip_text = "Profile options"
	_profile_row.gui_input.connect(_on_profile_row_input)
	# Hovering the row highlights the username and the avatar frame border in gold.
	_profile_row.mouse_entered.connect(_on_profile_row_hover.bind(true))
	_profile_row.mouse_exited.connect(_on_profile_row_hover.bind(false))
	bar.add_child(_profile_row)

	# Square avatar.
	_profile_pic_frame = PanelContainer.new()
	_profile_pic_frame.add_theme_stylebox_override("panel", _pic_frame_style(PIC_FRAME_BORDER))
	_profile_pic_frame.custom_minimum_size = Vector2(120, 120)
	_profile_pic_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_profile_pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_row.add_child(_profile_pic_frame)

	_profile_pic = TextureRect.new()
	_profile_pic.custom_minimum_size = Vector2(108, 108)
	_profile_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_pic_frame.add_child(_profile_pic)

	_profile_name_label = Label.new()
	_profile_name_label.add_theme_font_size_override("font_size", 60)
	_profile_name_label.add_theme_color_override("font_color", USERNAME_COLOR)
	_profile_name_label.add_theme_constant_override("outline_size", 6)
	_profile_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_row.add_child(_profile_name_label)

	# --- Spacer pushes the doubloon counter to the right ---
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# --- Right: the Shop button (grey fill, gold border) — "SHOP" + a gold coin + the
	# doubloon total. Opens the deck builder on its Shop tab. ---
	_shop_button = PanelContainer.new()
	_shop_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shop_button.tooltip_text = "Open the Shop"
	_shop_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_shop_button.add_theme_stylebox_override("panel", _shop_button_style(HIGHLIGHT_GOLD))
	# A click opens the Shop; hovering lifts the border + labels to the brighter gold.
	_shop_button.gui_input.connect(_on_shop_button_input)
	_shop_button.mouse_entered.connect(_on_shop_hover.bind(true))
	_shop_button.mouse_exited.connect(_on_shop_hover.bind(false))
	bar.add_child(_shop_button)

	# The button's content (label + coin + count), padded by the panel's content margins.
	var shop_content: HBoxContainer = HBoxContainer.new()
	shop_content.alignment = BoxContainer.ALIGNMENT_CENTER
	shop_content.add_theme_constant_override("separation", 12)
	shop_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shop_button.add_child(shop_content)

	# The SHOP title reads in gold with a white text border at the full label size.
	_shop_label = _make_shop_text("SHOP", SHOP_FONT_SIZE, HIGHLIGHT_GOLD, Color.WHITE)
	shop_content.add_child(_shop_label)

	# A gold coin with a black border twice the normal thickness, sized to half the SHOP text
	# height and anchored to the bottom of the row so it sits on the title's baseline.
	var coin: Panel = MenuStyle.make_coin(SHOP_FONT_SIZE / 2, Color.BLACK, 2.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_END
	shop_content.add_child(coin)

	# Doubloon count: gold fill with a black outline twice the normal thickness, half the SHOP
	# text height, bottom-anchored to sit alongside the coin.
	_doubloon_count_label = _make_shop_text("0", SHOP_FONT_SIZE / 2, HIGHLIGHT_GOLD, Color.BLACK, 12)
	_doubloon_count_label.size_flags_vertical = Control.SIZE_SHRINK_END
	_doubloon_count_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	shop_content.add_child(_doubloon_count_label)

func _refresh_top_bar() -> void:
	_refresh_doubloon_display()
	_refresh_profile_display()

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_display()

func _refresh_doubloon_display() -> void:
	if _doubloon_count_label != null:
		_doubloon_count_label.text = str(CurrencyMgr.get_doubloons_raw())

## An outlined label used for the Shop button's "SHOP" text and doubloon count. The fill
## and outline colours, font size, and outline thickness are passed in so the title (gold
## fill, white outline) and the doubloon count (gold fill, thicker black outline, smaller,
## bottom-anchored) can share one builder.
func _make_shop_text(text: String, font_size: int, font_color: Color, outline_color: Color, outline_size: int = 6) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", font_color)
	label.add_theme_constant_override("outline_size", outline_size)
	label.add_theme_color_override("font_outline_color", outline_color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

## Grey-filled, gold-bordered stylebox for the Shop button (border colour varies by state).
func _shop_button_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.22, 0.22, 0.24)
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

## The avatar frame's stylebox, parameterised by border colour (grey at rest, gold on hover).
func _pic_frame_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.12, 0.18, 1.0)
	style.border_color = border
	style.set_border_width_all(4)
	style.set_corner_radius_all(8)
	return style

## Highlights the username + avatar frame border in gold while the profile row is hovered.
func _on_profile_row_hover(hovering: bool) -> void:
	if _profile_name_label != null:
		_profile_name_label.add_theme_color_override(
			"font_color", HIGHLIGHT_GOLD if hovering else USERNAME_COLOR)
	if _profile_pic_frame != null:
		_profile_pic_frame.add_theme_stylebox_override(
			"panel", _pic_frame_style(HIGHLIGHT_GOLD if hovering else PIC_FRAME_BORDER))

## Lifts the Shop button's panel border + doubloon count to the brighter gold on hover.
## The SHOP title stays white in every state.
func _on_shop_hover(hovering: bool) -> void:
	var color: Color = HIGHLIGHT_GOLD_BRIGHT if hovering else HIGHLIGHT_GOLD
	if _shop_button != null:
		_shop_button.add_theme_stylebox_override("panel", _shop_button_style(color))
	if _doubloon_count_label != null:
		_doubloon_count_label.add_theme_color_override("font_color", color)

# ---------------------------------------------------------------------------
# Shop (deck builder opened on its Shop tab)
# ---------------------------------------------------------------------------

## Opens the Shop on a left click of the Shop button.
func _on_shop_button_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_shop_button_pressed()

func _on_shop_button_pressed() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()
		return
	if _shop_overlay != null:
		return
	var scene: PackedScene = load(DECK_BUILDER_PATH)
	if scene == null:
		push_warning("ProfileBar: could not load deck_builder.tscn")
		return
	var builder: Control = scene.instantiate()
	# Set before add_child() so the builder's _ready() opens on the Shop tab.
	builder.start_on_shop_tab = true
	add_child(builder)
	_shop_overlay = builder
	builder.back_requested.connect(_close_shop)

func _close_shop() -> void:
	if _shop_overlay != null:
		_shop_overlay.queue_free()
		_shop_overlay = null

func _refresh_profile_display() -> void:
	if _profile_name_label == null:
		return
	_profile_name_label.text = ProfileMgr.get_username() if ProfileMgr.has_profile() else "—"
	var pic_id: StringName = ProfileMgr.get_profile_picture()
	var tex: Texture2D = CardDatabase.get_card_texture(pic_id) if pic_id != &"" else null
	_profile_pic.texture = tex

func _on_profile_changed(_username: String) -> void:
	_refresh_top_bar()

func _on_profile_deleted() -> void:
	_refresh_top_bar()
	# Back to first-run so a fresh account can be created.
	_show_first_run()

func _on_profile_picture_changed(_card_id: StringName) -> void:
	_refresh_profile_display()

# ---------------------------------------------------------------------------
# Modal overlay helper
# ---------------------------------------------------------------------------

## Builds a full-screen modal: a dim click-blocking background with a centered dark
## panel. Returns {overlay: Control, content: VBoxContainer}; the caller fills content
## and frees overlay when done.
func _make_modal(panel_min: Vector2) -> Dictionary:
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = panel_min
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	return {"overlay": overlay, "content": content}

# ---------------------------------------------------------------------------
# First-run prompt: username + starter deck
# ---------------------------------------------------------------------------

func _show_first_run() -> void:
	if _first_run_overlay != null:
		return

	# Full-screen overlay (not the small centered modal): the first-run prompt owns
	# the whole screen and its content scales to fill it.
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_first_run_overlay = overlay

	# Opaque backdrop so nothing behind the prompt shows through.
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)

	# Margin frame insets the content from the screen edges at any resolution.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 56)
	overlay.add_child(margin)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	margin.add_child(content)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Welcome, Challenger", 56)
	content.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Create your profile. Your username saves your unlocked cards, " \
		+ "custom decks, custom cards, and doubloons."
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

	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Enter a username"
	name_edit.max_length = 24
	name_edit.add_theme_font_size_override("font_size", 28)
	content.add_child(name_edit)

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

	var status: Label = Label.new()
	status.add_theme_font_size_override("font_size", 22)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_color", Color("#CCAA33"))

	var confirm: Button = Button.new()
	confirm.text = "Start Playing"
	MenuStyle.style_menu_button(confirm, 30, 360, 64)
	confirm.disabled = true

	# One colored button per S25 guild; picking one seeds that guild's COMMON deck.
	var starter_guilds: Array[int] = _s25_guilds()
	var selected: Array[int] = [-1]
	var deck_buttons: Array[Button] = []
	for i: int in starter_guilds.size():
		var btn: Button = _build_faction_button(starter_guilds[i])
		var idx: int = i
		btn.pressed.connect(func() -> void:
			selected[0] = idx
			for j: int in deck_buttons.size():
				deck_buttons[j].button_pressed = (j == idx)
			confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
		)
		deck_buttons.append(btn)
		deck_grid.add_child(btn)

	name_edit.text_changed.connect(func(_t: String) -> void:
		confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
	)

	confirm.pressed.connect(func() -> void:
		var uname: String = name_edit.text.strip_edges()
		if uname.is_empty():
			status.text = "Enter a username first."
			return
		if selected[0] < 0:
			status.text = "Pick a faction."
			return
		ProfileMgr.create_profile(uname, _common_deck_path(starter_guilds[selected[0]]))
		_close_first_run()
	)

	content.add_child(confirm)
	content.add_child(status)
	name_edit.grab_focus()

## Returns the six S25 guilds, in enum order, for the first-run faction picker.
func _s25_guilds() -> Array[int]:
	var guilds: Array[int] = []
	for guild: int in Constants.GUILD_SEASON_MAP:
		if Constants.GUILD_SEASON_MAP[guild] == Constants.Season.S25:
			guilds.append(guild)
	return guilds

## Resolves a guild enum to its COMMON default deck path by naming convention
## (e.g. IMPERIAL_LEGION → common_imperial_legion.tres).
func _common_deck_path(guild: int) -> String:
	var key: String = Constants.GuildFaction.keys()[guild].to_lower()
	return "%scommon_%s.tres" % [COMMON_DECK_DIR, key]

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

func _close_first_run() -> void:
	if _first_run_overlay != null:
		_first_run_overlay.queue_free()
		_first_run_overlay = null

# ---------------------------------------------------------------------------
# Profile dropdown (change picture / delete account)
# ---------------------------------------------------------------------------

func _on_profile_row_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_profile_dropdown()

func _open_profile_dropdown() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()
		return
	var menu: PopupMenu = PopupMenu.new()
	menu.add_item("Change Profile Picture", 0)
	menu.add_item("Player Stats", 2)
	# The doubloon dev editor lives here now that the top-bar button opens the Shop.
	menu.add_item("Edit Doubloons (dev)", 3)
	menu.add_separator()
	menu.add_item("Delete Account", 1)

	# Dropdown text is twice the default size and scales with the screen so it stays
	# readable across resolutions.
	var screen_h: float = get_viewport().get_visible_rect().size.y
	menu.add_theme_font_size_override("font_size", int(clamp(screen_h * 0.035, 24, 56)))
	# Delete Account is flagged as the destructive option. Godot 4's PopupMenu has no
	# per-item font-colour API, so mark it with a warning glyph instead of red text.
	var delete_idx: int = menu.get_item_index(1)
	menu.set_item_text(delete_idx, "⚠ Delete Account")

	add_child(menu)
	menu.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			_show_picture_picker()
		elif id == 2:
			_show_player_stats()
		elif id == 3:
			_on_doubloon_button_pressed()
		elif id == 1:
			_confirm_delete_account()
	)
	menu.popup_hide.connect(menu.queue_free)
	var below: Vector2 = _profile_row.get_screen_position() + Vector2(0, _profile_row.size.y + 4)
	menu.position = Vector2i(below)
	menu.popup()

# ---------------------------------------------------------------------------
# Player stats (read-only summary of saved progress)
# ---------------------------------------------------------------------------

## Shows a popup with the player's saved stats: current/lifetime doubloons, unique
## cards unlocked, and Campaign wins broken down by rarity tier.
func _show_player_stats() -> void:
	if _player_stats != null:
		return
	var modal: Dictionary = _make_modal(Vector2(520, 0))
	_player_stats = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Player Stats", 24)
	content.add_child(title)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(grid)

	_add_stat_row(grid, "Current Doubloons", str(CurrencyMgr.get_doubloons_raw()))
	_add_stat_row(grid, "Lifetime Doubloons", str(CurrencyMgr.get_lifetime_doubloons()))
	_add_stat_row(grid, "Unique Cards Unlocked", str(CardCollectionMgr.get_unique_card_count()))

	_add_stat_section(grid, "Campaign Wins")
	_add_stat_row(grid, "    Common", str(StatsMgr.get_campaign_wins("common")))
	_add_stat_row(grid, "    Odd", str(StatsMgr.get_campaign_wins("odd")))
	_add_stat_row(grid, "    Rare", str(StatsMgr.get_campaign_wins("rare")))
	_add_stat_row(grid, "    Exotic", str(StatsMgr.get_campaign_wins("exotic")))

	var close: Button = Button.new()
	close.text = "Close"
	MenuStyle.style_menu_button(close, 16, 160, 40)
	close.pressed.connect(_close_player_stats)
	content.add_child(close)

## Appends a label/value pair as one row of the stats table.
func _add_stat_row(grid: GridContainer, label_text: String, value_text: String) -> void:
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	grid.add_child(name_lbl)

	var value_lbl: Label = Label.new()
	value_lbl.text = value_text
	value_lbl.add_theme_font_size_override("font_size", 16)
	value_lbl.add_theme_color_override("font_color", Color.WHITE)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(value_lbl)

## Appends a section header row (a highlighted label in the first column).
func _add_stat_section(grid: GridContainer, text: String) -> void:
	var header: Label = Label.new()
	header.text = text
	header.add_theme_font_size_override("font_size", 17)
	header.add_theme_color_override("font_color", Color("#FFD24A"))
	grid.add_child(header)
	# Empty cell to keep the two-column grid aligned.
	grid.add_child(Control.new())

func _close_player_stats() -> void:
	if _player_stats != null:
		_player_stats.queue_free()
		_player_stats = null

# ---------------------------------------------------------------------------
# Profile picture picker (unlocked cards only)
# ---------------------------------------------------------------------------

func _show_picture_picker() -> void:
	if _picture_picker != null:
		return
	var modal: Dictionary = _make_modal(Vector2(780, 580))
	_picture_picker = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Choose Profile Picture", 24)
	content.add_child(title)

	var hint: Label = Label.new()
	hint.text = "Only cards you have unlocked can be used as a profile picture."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(hint)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(720, 440)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	# Gate available pictures by ownership: only unlocked cards qualify (invariant — card
	# acquisition flows through CardCollectionMgr, so has_card is the unlock source of truth).
	var shown: int = 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		if not CardCollectionMgr.has_card(card.id):
			continue
		var tex: Texture2D = CardDatabase.get_card_texture(card.id)
		if tex == null:
			continue
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(80, 80)
		btn.tooltip_text = card.card_name
		btn.icon = tex
		btn.expand_icon = true
		var cid: StringName = card.id
		btn.pressed.connect(func() -> void:
			ProfileMgr.set_profile_picture(cid)
			_close_picture_picker()
		)
		grid.add_child(btn)
		shown += 1

	if shown == 0:
		var empty: Label = Label.new()
		empty.text = "You haven't unlocked any cards with art yet."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_font_size_override("font_size", 15)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		grid.add_child(empty)

	var cancel: Button = Button.new()
	cancel.text = "Cancel"
	MenuStyle.style_menu_button(cancel, 16, 160, 40)
	cancel.pressed.connect(_close_picture_picker)
	content.add_child(cancel)

func _close_picture_picker() -> void:
	if _picture_picker != null:
		_picture_picker.queue_free()
		_picture_picker = null

# ---------------------------------------------------------------------------
# Delete account (with a second confirmation prompt)
# ---------------------------------------------------------------------------

func _confirm_delete_account() -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Delete Account"
	dialog.dialog_text = ("Permanently delete '%s'?\n\nThis erases your unlocked cards, "
		+ "custom decks, custom cards, and doubloons.\n"
		+ "This cannot be undone.") % ProfileMgr.get_username()
	dialog.ok_button_text = "Delete Forever"
	dialog.get_cancel_button().text = "Cancel"
	add_child(dialog)
	dialog.confirmed.connect(ProfileMgr.delete_active_profile)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

# ---------------------------------------------------------------------------
# Dev doubloon editor
# ---------------------------------------------------------------------------

func _on_doubloon_button_pressed() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()
		return
	if _doubloon_editor != null:
		return
	var modal: Dictionary = _make_modal(Vector2(440, 0))
	_doubloon_editor = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Edit Doubloons", 22)
	content.add_child(title)

	var hint: Label = Label.new()
	hint.text = "Set your doubloon total to test currency-gated features."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(hint)

	var edit: LineEdit = LineEdit.new()
	edit.text = str(CurrencyMgr.get_doubloons_raw())
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_size_override("font_size", 20)
	content.add_child(edit)

	var quick: HBoxContainer = HBoxContainer.new()
	quick.alignment = BoxContainer.ALIGNMENT_CENTER
	quick.add_theme_constant_override("separation", 6)
	for amt: int in [-100, 100, 1000]:
		var qbtn: Button = Button.new()
		qbtn.text = "%+d" % amt
		MenuStyle.style_menu_button(qbtn, 14, 86, 34)
		var delta: int = amt
		qbtn.pressed.connect(func() -> void:
			edit.text = str(maxi(edit.text.to_int() + delta, 0))
		)
		quick.add_child(qbtn)
	var zero_btn: Button = Button.new()
	zero_btn.text = "0"
	MenuStyle.style_menu_button(zero_btn, 14, 60, 34)
	zero_btn.pressed.connect(func() -> void: edit.text = "0")
	quick.add_child(zero_btn)
	content.add_child(quick)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)

	var set_btn: Button = Button.new()
	set_btn.text = "Set"
	MenuStyle.style_menu_button(set_btn, 16, 130, 40)
	set_btn.pressed.connect(func() -> void:
		CurrencyMgr.set_doubloons(maxi(edit.text.to_int(), 0))
		_close_doubloon_editor()
	)
	row.add_child(set_btn)

	var cancel: Button = Button.new()
	cancel.text = "Cancel"
	MenuStyle.style_menu_button(cancel, 16, 130, 40)
	cancel.pressed.connect(_close_doubloon_editor)
	row.add_child(cancel)

	content.add_child(row)
	edit.grab_focus()

func _close_doubloon_editor() -> void:
	if _doubloon_editor != null:
		_doubloon_editor.queue_free()
		_doubloon_editor = null
