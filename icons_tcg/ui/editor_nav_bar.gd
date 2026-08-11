## EditorNavBar — the shared bottom bar for the card-tooling screens (the Shop and Deck Builder tabs
## of the deck builder scene, the Deck Editor, and the Card Editor).
##
## It carries only the DEVELOPER views plus BACK. SHOP and DECK BUILDER used to sit here too, but
## every one of these screens also mounts a ProfileBar whose SHOP and DECK buttons now navigate to
## exactly the same two places (ProfileBar.shop_button_action / deck_button_action) — two bars
## offering the same pair of destinations is one bar too many, so the bottom copies were dropped.
## `View.SHOP` and `View.DECK_BUILDER` remain in the enum: they are still the vocabulary the hosts
## use to talk about those destinations, they simply no longer have buttons here.
##
## DECK EDITOR and CARD EDITOR are shown only while their DevTools mod toggle is on (flipped from
## the Mods submenu) and hidden again the moment it is toggled off. Both are painted ORANGE so a
## developer tool never reads as ordinary navigation. A solid-red BACK button is pinned to the right,
## carrying the same filled weight as the dev buttons so it reads as a real control on every screen
## this bar is hosted on (Shop / Deck Builder tabs, Deck Editor, Card Editor).
##
## The bar is purely a navigation surface. Pressing a button other than the current view emits
## `nav_requested(view)`; the host screen decides whether that means swapping a tab in place or
## loading another scene. BACK emits `back_requested`. The current view's button reads as active
## (full white) while the others are dimmed, and pressing it is a no-op.
class_name EditorNavBar
extends HBoxContainer

## The four navigable views. SHOP and DECK_BUILDER have no button on this bar (see the class docs)
## but are still emitted through it by hosts and used to set the active view.
enum View { SHOP, DECK_BUILDER, DECK_EDITOR, CARD_EDITOR }

## Fill for the developer-tool buttons. Orange is the bar's "this is a dev tool" signal, distinct
## from the plain grey nav buttons and from BACK's red.
const DEV_BUTTON_COLOR: Color = Color("#C2661E")
const DEV_BUTTON_HOVER: Color = Color("#E07C2A")
const DEV_BUTTON_PRESSED: Color = Color("#944B16")

signal nav_requested(view: int)
signal back_requested

## The view the hosting screen currently shows.
var _current_view: int = View.SHOP

## view (int) -> Button, for restyling the active/inactive state and toggling dev-tool visibility.
var _buttons: Dictionary = {}

## When false the DECK EDITOR / CARD EDITOR buttons are never shown, regardless of the DevTools
## toggles. The Deck Editor and Card Editor edit the shipped Icons & Minions content (TCG decks /
## cards), which is meaningless from a mini-game's roster builder — so a bar hosted there (roster
## mode) hides them, leaving the bar as BACK alone.
var _allow_editor_views: bool = true

## Sets the active view, dimming the others. Safe to call before the bar enters the tree (the
## buttons aren't built until _ready, so this just records the value until then).
func set_current_view(view: int) -> void:
	_current_view = view
	_refresh_active_state()

## Allows or forbids the developer DECK EDITOR / CARD EDITOR buttons. Safe to call before the bar
## enters the tree. When forbidden they stay hidden even with their DevTools toggle on.
func set_editor_views_allowed(allowed: bool) -> void:
	_allow_editor_views = allowed
	_refresh_dev_visibility()

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 60
	add_theme_constant_override("separation", 12)
	_build()
	# The two editor buttons mirror the global DevTools toggles (set from the Mods submenu), so
	# flipping them there shows/hides the buttons on every live nav bar at once.
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_dev_visibility())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_dev_visibility())
	_refresh_dev_visibility()
	_refresh_active_state()

func _build() -> void:
	# Developer views only — SHOP and DECK BUILDER live on the ProfileBar now (see class docs).
	add_child(_make_nav_button("DECK EDITOR", View.DECK_EDITOR))
	add_child(_make_nav_button("CARD EDITOR", View.CARD_EDITOR))

	# A wider gap pushes BACK to the right while the nav buttons stay bottom-left.
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 2.0
	add_child(spacer)

	var back_btn: Button = _make_nav_button("BACK", -1)
	# BACK reads as the leave action: SOLID red fill + white text, matching the solid-filled weight of
	# the orange dev-tool buttons beside it. The old grey-fill/red-outline treatment read as a disabled
	# or secondary control next to them, which is why it was easy to miss on the Shop / Deck tabs.
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	add_child(back_btn)

	# One shared, responsive font size across the whole bar. Hidden buttons (size 0) are skipped
	# by the fitter and pick up the shared size once they become visible and get a real width.
	MenuStyle.normalize_button_fonts([
		_buttons[View.DECK_EDITOR], _buttons[View.CARD_EDITOR], back_btn], 28, 14)

## A bottom-bar nav button: equal-width (expands to share the bar), full-height, clipped text.
## Buttons carrying a real view register in _buttons and route their press through _on_nav_pressed;
## the BACK button (view < 0) is wired by the caller instead.
func _make_nav_button(text: String, view: int) -> Button:
	var button: Button = Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 20, 0, 0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button.size_flags_stretch_ratio = 1.0
	button.custom_minimum_size = Vector2.ZERO
	button.clip_text = true
	if view >= 0:
		# Every remaining nav button is a developer tool, so all of them get the orange treatment;
		# BACK (view < 0) keeps the red the caller applies.
		MenuStyle.apply_button_palette(button, DEV_BUTTON_COLOR, DEV_BUTTON_HOVER,
			DEV_BUTTON_PRESSED, DEV_BUTTON_COLOR.darkened(0.5))
		button.pressed.connect(_on_nav_pressed.bind(view))
		_buttons[view] = button
	return button

## A nav button press requests that view — unless it is already the current one, which is a no-op.
func _on_nav_pressed(view: int) -> void:
	if view == _current_view:
		return
	nav_requested.emit(view)

## Shows the DECK EDITOR / CARD EDITOR buttons only while their DevTools mod toggle is on AND this
## bar permits them (a roster-mode host hides them outright).
func _refresh_dev_visibility() -> void:
	if _buttons.has(View.DECK_EDITOR):
		_buttons[View.DECK_EDITOR].visible = _allow_editor_views and DevTools.is_deck_editor_enabled()
	if _buttons.has(View.CARD_EDITOR):
		_buttons[View.CARD_EDITOR].visible = _allow_editor_views and DevTools.is_card_editor_enabled()

## Highlights the current view's button (full white) and dims the rest.
func _refresh_active_state() -> void:
	for view: int in _buttons:
		var btn: Button = _buttons[view]
		btn.modulate = Color.WHITE if view == _current_view else Color(0.5, 0.5, 0.55)
