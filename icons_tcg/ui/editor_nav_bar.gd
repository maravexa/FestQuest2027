## EditorNavBar — the shared DEVELOPER nav cluster for the card-tooling screens (the Shop and Deck
## Builder tabs of the deck builder scene, the Deck Editor, and the Card Editor).
##
## It used to be a full-width BOTTOM bar carrying these buttons plus BACK. On a phone that cost 60 px
## of canvas height for a strip that is EMPTY on any build without DevTools on — so BACK became the
## top bar's red ✕ (see ExitButton) and what is left leads its host's own action row: the deck
## builder's deck-controls row (ahead of the Format toggle) and the card editor's top bar. It is
## compact now, taking only the width its buttons need, and it deliberately does NOT live on the
## ProfileBar — that bar is identity + navigation, not a home for tooling.
##
## It carries only the DEVELOPER views. SHOP and DECK BUILDER used to sit here too, but
## every one of these screens also mounts a ProfileBar whose SHOP and DECK buttons now navigate to
## exactly the same two places (ProfileBar.shop_button_action / deck_button_action) — two bars
## offering the same pair of destinations is one bar too many, so the bottom copies were dropped.
## `View.SHOP` and `View.DECK_BUILDER` remain in the enum: they are still the vocabulary the hosts
## use to talk about those destinations, they simply no longer have buttons here.
##
## DECK EDITOR and CARD EDITOR are shown only while their DevTools mod toggle is on (flipped from
## the Mods submenu) and hidden again the moment it is toggled off. Both wear the shared DEV-TOOL
## badge — black fill, green border and text (`MenuStyle.style_dev_tool_button`) — the same treatment
## as the ProfileBar ">_" Dev Console button, so every developer entry point in the game reads as one
## family and never as ordinary navigation.
##
## The bar is purely a navigation surface. Pressing a button other than the current view emits
## `nav_requested(view)`; the host screen decides whether that means swapping a tab in place or
## loading another scene. The current view's button reads as active (full white) while the others
## are dimmed, and pressing it is a no-op.
class_name EditorNavBar
extends HBoxContainer

## The four navigable views. SHOP and DECK_BUILDER have no button on this bar (see the class docs)
## but are still emitted through it by hosts and used to set the active view.
enum View { SHOP, DECK_BUILDER, DECK_EDITOR, CARD_EDITOR }

## Height of one nav chip. Matches the other top-bar chips rather than the old bottom bar's 60 px
## cell; UITouch floors it to a finger target on a touchscreen.
const NAV_BUTTON_HEIGHT: int = 44

signal nav_requested(view: int)

## The view the hosting screen currently shows.
var _current_view: int = View.SHOP

## view (int) -> Button, for restyling the active/inactive state and toggling dev-tool visibility.
var _buttons: Dictionary = {}

## > 0 once set_vertical_layout() has been called: the per-chip height of the one-per-line stack.
var _vertical_height: int = 0
## The internal VBox the chips are re-homed into in vertical layout (null while horizontal).
var _vbox: VBoxContainer = null

## When false the DECK EDITOR / CARD EDITOR buttons are never shown, regardless of the DevTools
## toggles. The Deck Editor and Card Editor edit the shipped Icons & Minions content (TCG decks /
## cards), which is meaningless from a mini-game's roster builder — so a bar hosted there (roster
## mode) hides them, leaving the bar as BACK alone.
var _allow_editor_views: bool = true

## Lays the chips out one per line at `button_height`, filling the host's width, instead of the
## default compact horizontal cluster. Used by the editors' left CONTROLS columns, where the bar is
## one group inside a vertical stack of same-sized buttons rather than a strip in a top bar.
##
## An HBoxContainer cannot stack vertically, so the bar re-parents its chips into an internal VBox
## and keeps itself out of the way (shrink-to-fit, no separation of its own). Call before or after
## _ready — the chips are re-homed either way.
func set_vertical_layout(button_height: int = NAV_BUTTON_HEIGHT) -> void:
	_vertical_height = button_height
	_apply_vertical_layout()

## Every nav chip, so a host that fits one shared font size across its whole button column can
## include these in the fit (see CardEditorController._setup_controls_panel).
func get_buttons() -> Array:
	return _buttons.values()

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
	# Compact: the cluster takes the width its buttons need and no more, because it now sits inside
	# the top bar next to the profile row rather than spanning a bar of its own.
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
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

	# One shared, responsive font size across the cluster. Hidden buttons (size 0) are skipped by the
	# fitter and pick up the shared size once they become visible and get a real width.
	#
	# SKIPPED in vertical layout: there the chips are two buttons in a host's column of same-sized
	# controls, and that host fits ONE size across the whole column (get_buttons() exists for exactly
	# that). Two fitters on the same buttons is a race — both re-run on `resized`, and whichever
	# lands last wins, so the chips would settle a point or two off every other button in the column.
	if _vertical_height <= 0:
		MenuStyle.normalize_button_fonts([
			_buttons[View.DECK_EDITOR], _buttons[View.CARD_EDITOR]], 28, 14)
	# A vertical layout requested before the chips existed is applied now that they do.
	_apply_vertical_layout()

## Moves the chips into a one-per-line VBox at the requested height (no-op until both the chips and
## a requested height exist, so the call order of set_vertical_layout / _ready does not matter).
func _apply_vertical_layout() -> void:
	if _vertical_height <= 0 or _buttons.is_empty():
		return
	if _vbox == null:
		_vbox = VBoxContainer.new()
		_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_vbox.add_theme_constant_override("separation", 6)
		add_child(_vbox)
	# The bar itself stops being a cluster: it fills its host's width and holds only the VBox.
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	add_theme_constant_override("separation", 0)
	for view: int in _buttons:
		var btn: Button = _buttons[view]
		if btn.get_parent() != _vbox:
			btn.reparent(_vbox, false)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		btn.custom_minimum_size = Vector2(0, UITouch.button_height(_vertical_height))

## One nav chip, sized to sit in the top bar beside the profile row: its own width, a finger-sized
## height, clipped text. Registers in _buttons and routes its press through _on_nav_pressed.
func _make_nav_button(text: String, view: int) -> Button:
	var button: Button = Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 20, 0, NAV_BUTTON_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.clip_text = true
	# Every nav button (DECK EDITOR / CARD EDITOR) is a developer tool, so both wear the shared
	# dev-tool badge — black fill, green border and text, the same treatment as the ProfileBar ">_"
	# Dev Console button.
	MenuStyle.style_dev_tool_button(button)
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
