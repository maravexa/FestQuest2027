## EditorNavBar — the shared bottom navigation bar for the four card-tooling screens: the Shop
## and the Deck Builder (two tabs of the deck builder scene), the Deck Editor, and the Card
## Editor. Every one of those screens mounts an identical copy of this bar so a developer can
## hop directly between all four. The SHOP and DECK BUILDER buttons are always present; the DECK
## EDITOR and CARD EDITOR buttons are developer tools, shown only while their DevTools mod toggle
## is on (flipped from the Mods submenu) and hidden again the moment it is toggled off. A red
## BACK button is pinned to the right.
##
## The bar is purely a navigation surface. Pressing a button other than the current view emits
## `nav_requested(view)`; the host screen decides whether that means swapping a tab in place
## (Shop <-> Deck Builder, which avoids reloading the card catalogue) or loading another scene.
## BACK emits `back_requested`. The current view's button reads as active (full white) while the
## others are dimmed, and pressing it is a no-op.
class_name EditorNavBar
extends HBoxContainer

## The four navigable views. Order matches the bar's left-to-right button order.
enum View { SHOP, DECK_BUILDER, DECK_EDITOR, CARD_EDITOR }

signal nav_requested(view: int)
signal back_requested

## The view the hosting screen currently shows.
var _current_view: int = View.SHOP

## view (int) -> Button, for restyling the active/inactive state and toggling dev-tool visibility.
var _buttons: Dictionary = {}

## When false the DECK EDITOR / CARD EDITOR buttons are never shown, regardless of the DevTools
## toggles. The Deck Editor and Card Editor edit the shipped Icons & Minions content (TCG decks /
## cards), which is meaningless from a mini-game's roster builder — so a bar hosted there (roster
## mode) hides them and leaves only SHOP / DECK BUILDER + BACK.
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
	add_child(_make_nav_button("SHOP", View.SHOP))
	add_child(_make_nav_button("DECK BUILDER", View.DECK_BUILDER))
	add_child(_make_nav_button("DECK EDITOR", View.DECK_EDITOR))
	add_child(_make_nav_button("CARD EDITOR", View.CARD_EDITOR))

	# A wider gap pushes BACK to the right while the nav buttons stay bottom-left.
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 2.0
	add_child(spacer)

	var back_btn: Button = _make_nav_button("BACK", -1)
	# BACK reads as the leave action: grey fill, red border + red text.
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	add_child(back_btn)

	# One shared, responsive font size across the whole bar. Hidden buttons (size 0) are skipped
	# by the fitter and pick up the shared size once they become visible and get a real width.
	MenuStyle.normalize_button_fonts([
		_buttons[View.SHOP], _buttons[View.DECK_BUILDER],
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
