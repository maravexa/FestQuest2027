## CardPickerPopup — a centered, dim-backed modal that hosts the shared CardBrowserController (the full
## filterable card grid the shop / deck builder use) for "pick a card" flows.
##
## The card editor's Load Card / Compare pickers use it; the deck builder and sandbox wrap the same
## browser similarly and could adopt it. A single click emits card_picked(def); the Close button,
## a click on the dim backdrop, or the host's own ESC handling emit dismissed. The host owns what a
## pick MEANS (load it, compare it, …), closing (call close()), and any highlight suppression around
## open/close — this widget is just the shell + grid.
class_name CardPickerPopup
extends Control

signal card_picked(card_def: CardDefinition)
signal dismissed

const _CARD_BROWSER_SCENE: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")

var _panel: PanelContainer = null
var _browser: CardBrowserController = null
var _title_label: Label = null
var _card_source: Array = []
var _card_source_overridden := false
var _tile_factory: Callable


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()


## Builds the dim backdrop, the centered framed panel, the title / Close button, and the card browser
## with its lifted left filter column. Runs in _ready() (so this node is already in the tree), which is
## what lets SideFilterLayout.install() find the browser's filter bar: that bar only exists once the
## browser's _ready() / _build_ui() has run, and that only fires while the browser is INSIDE the tree.
## Installing while detached would no-op the lift and the filter bar would build full-width across the
## top of the grid instead (the "filters fill the whole panel" bug).
func _build() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			dismissed.emit())
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_panel)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	_panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = "Load Card"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.add_theme_color_override("font_color", Color("#3FBF3F"))
	vbox.add_child(_title_label)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	MenuStyle.style_menu_button(close_btn, 15, 0, 36)
	MenuStyle.style_exit_button(close_btn)
	close_btn.pressed.connect(func() -> void: dismissed.emit())
	vbox.add_child(close_btn)

	# A single click loads + closes (the sandbox spawn-menu pattern). SideFilterLayout inserts the grid
	# + lifted filter column above Close.
	_browser = _CARD_BROWSER_SCENE.instantiate()
	_browser.menu_tiles = true
	_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_browser.card_selected.connect(func(def: CardDefinition) -> void: card_picked.emit(def))
	if _card_source_overridden:
		_browser.set_card_source(_card_source)
	if _tile_factory.is_valid():
		_browser.tile_factory = _tile_factory
	SideFilterLayout.install(vbox, _browser, close_btn)
	_browser.set_compact_mode(true)


## Reveals seasons the profile has not unlocked yet (see CardBrowserController.set_show_locked_seasons).
## Off by default, matching every player-facing grid; an authoring host behind a DevTools toggle — the
## Card Editor — turns it on so it can load any shipped card regardless of campaign progress.
func set_show_locked_seasons(show_locked: bool) -> void:
	if _browser != null:
		_browser.set_show_locked_seasons(show_locked)

## Lets shared authoring tools provide a game/mod catalogue without registering it globally.
func set_card_source(cards: Array) -> void:
	_card_source = cards
	_card_source_overridden = true
	if _browser != null:
		_browser.set_card_source(cards)

## Lets alternate rulesets render their own HandCard subclass in the shared picker.
func set_tile_factory(factory: Callable) -> void:
	_tile_factory = factory
	if _browser != null:
		_browser.tile_factory = factory


## Overrides the title (default "Load Card") — e.g. "Compare With…".
func set_title(text: String) -> void:
	if _title_label != null:
		_title_label.text = text


## Sizes the panel to most of the viewport and shows the popup.
func open() -> void:
	var vp: Vector2 = get_viewport_rect().size
	if _panel != null:
		_panel.custom_minimum_size = Vector2(vp.x * 0.82, vp.y * 0.86)
	visible = true


func close() -> void:
	visible = false


func is_open() -> bool:
	return visible


## Rebuilds the grid so a just-saved / deleted card shows on the next open.
func refresh() -> void:
	if _browser != null:
		_browser.rebuild_pool()
