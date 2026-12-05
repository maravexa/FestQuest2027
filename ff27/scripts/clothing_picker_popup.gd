## ClothingPickerPopup — a modal grid picker for one equipment slot in the Character Creator's Clothing tab.
##
## Dim backdrop + centred panel (house style via MenuStyle.apply_popup_panel), a title (the slot name), a
## close button, and a scrolling GRID of item tiles — each a 3D thumbnail (OutfitThumbnailRenderer) with the
## item name beneath. The first tile is always "None" (clears the slot). The currently-worn item gets a gold
## border. Picking a tile emits `item_picked(id)` (id == "" for None) and closes; clicking the backdrop or
## Close emits `dismissed`. Mirrors icons_tcg/ui/card_picker_popup.gd.
class_name ClothingPickerPopup
extends Control

signal item_picked(item_id: String)
signal dismissed

const TILE_PX: int = 96
const OVERLAYS := preload("res://shared/ui/overlay_host.gd")
const SAFE := preload("res://shared/ui/design/safe_region.gd")

var _renderer: OutfitThumbnailRenderer = null
var _entries: Array = []          # Array of { "id": String, "name": String, "color": Color }
var _equipped_id: String = ""
var _grid: GridContainer = null
var _panel: PanelContainer
var _close: Button
var _scroll: ScrollContainer
var _initial_tile: Control


## Configures and builds the popup. `entries` is the slot's items ({id,name,color}); `equipped_id` the worn
## one (highlighted); `renderer` the shared thumbnail renderer (kept alive by the creator).
func setup(title: String, entries: Array, equipped_id: String, renderer: OutfitThumbnailRenderer) -> void:
	_entries = entries
	_equipped_id = equipped_id
	_renderer = renderer
	_build(title)
	resized.connect(_layout)
	_layout()
	_focus_equipped.call_deferred()
	_fill_thumbnails()


func _build(title: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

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

	var panel := PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel = panel
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	header.add_child(title_lbl)
	var close_btn := MenuActionButton.make("Close", func() -> void: dismissed.emit(), {"context": &"main_title", "compact": true})
	_close = close_btn
	header.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_grid = GridContainer.new()
	_scroll = scroll
	scroll.follow_focus = true
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)

	for entry: Dictionary in _entries:
		_grid.add_child(_make_tile(entry))


func _layout() -> void:
	var inset := SAFE.insets(self)
	var available := size - Vector2(inset.x + inset.z, inset.y + inset.w)
	var width := minf(660, available.x - 64)
	_panel.custom_minimum_size = Vector2(width, minf(690, available.y - 64))
	_grid.columns = clampi(floori((width - 56) / (TILE_PX + 20)), 1, 5)
	var center := _panel.get_parent() as CenterContainer
	center.offset_left = inset.x
	center.offset_right = -inset.z
	center.offset_top = inset.y
	center.offset_bottom = -inset.w


func _focus_equipped() -> void:
	if _initial_tile != null:
		_initial_tile.grab_focus()
		_scroll.ensure_control_visible.call_deferred(_initial_tile)
	else:
		_close.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if OVERLAYS.is_active(self) and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()


## One tile: a thumbnail TextureButton over the item name. Picking it emits item_picked + closes.
func _make_tile(entry: Dictionary) -> Control:
	var id: String = str(entry.get("id", ""))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)

	var btn := TextureButton.new()
	btn.custom_minimum_size = Vector2(TILE_PX, TILE_PX)
	btn.ignore_texture_size = true
	btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn.set_meta("item_id", id)
	btn.accessibility_name = str(entry.get("name", id))
	if id == _equipped_id:
		_initial_tile = btn
		btn.accessibility_name += ", equipped"
	# Framed background; gold border on the equipped item.
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.12, 0.12, 0.16, 0.95)
	frame.set_corner_radius_all(6)
	frame.set_border_width_all(2)
	frame.border_color = Color(1.0, 0.82, 0.35) if id == _equipped_id else Color(0.35, 0.35, 0.45)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", frame)
	panel.custom_minimum_size = Vector2(TILE_PX, TILE_PX)
	panel.add_child(btn)
	var focus := ReferenceRect.new()
	focus.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus.border_color = PanelButtonFocus.RING_COLOR
	focus.border_width = PanelButtonFocus.RING_WIDTH
	focus.editor_only = false
	focus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus.hide()
	btn.add_child(focus)
	btn.focus_entered.connect(focus.show)
	btn.focus_exited.connect(focus.hide)
	btn.pressed.connect(func() -> void: item_picked.emit(id))
	col.add_child(panel)

	var name_lbl := Label.new()
	name_lbl.text = str(entry.get("name", id)) + ("\nEquipped" if id == _equipped_id and id != "" else "")
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.custom_minimum_size = Vector2(TILE_PX + 6, 0)
	UITextStandard.attach(name_lbl, UITextStandard.Role.CAPTION, {"context": &"main_title"})
	col.add_child(name_lbl)
	return col


## Lazily renders each tile's thumbnail and swaps it in when ready (None gets a "✕" tile). Sequential awaits
## keep the single shared viewport from racing; cached ids return instantly on re-open.
func _fill_thumbnails() -> void:
	var tiles: Array[Node] = _grid.get_children()
	for tile: Node in tiles:
		var btn: TextureButton = _find_texture_button(tile)
		if btn == null:
			continue
		var id: String = str(btn.get_meta("item_id", ""))
		if id == "":
			btn.texture_normal = _none_texture()
			continue
		if _renderer == null:
			continue
		var tex: Texture2D = await _renderer.render_thumbnail(id, TILE_PX)
		if is_instance_valid(btn):
			btn.texture_normal = tex


static func _find_texture_button(tile: Node) -> TextureButton:
	for n: Node in tile.find_children("*", "TextureButton", true, false):
		return n as TextureButton
	return null


## A simple "None" tile texture (dark with a muted ✕ feel — drawn as a plain dark swatch; the label says None).
func _none_texture() -> Texture2D:
	var img := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.16, 0.16, 0.2, 1.0))
	# diagonal slash so an empty slot reads as "none"
	for i: int in range(TILE_PX):
		var t: int = clampi(i, 0, TILE_PX - 1)
		img.set_pixel(t, t, Color(0.6, 0.6, 0.66))
		img.set_pixel(TILE_PX - 1 - t, t, Color(0.6, 0.6, 0.66))
	return ImageTexture.create_from_image(img)
