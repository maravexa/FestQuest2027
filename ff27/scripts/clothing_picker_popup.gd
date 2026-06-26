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
const COLUMNS: int = 3

var _renderer: OutfitThumbnailRenderer = null
var _entries: Array = []          # Array of { "id": String, "name": String, "color": Color }
var _equipped_id: String = ""
var _grid: GridContainer = null


## Configures and builds the popup. `entries` is the slot's items ({id,name,color}); `equipped_id` the worn
## one (highlighted); `renderer` the shared thumbnail renderer (kept alive by the creator).
func setup(title: String, entries: Array, equipped_id: String, renderer: OutfitThumbnailRenderer) -> void:
	_entries = entries
	_equipped_id = equipped_id
	_renderer = renderer
	_build(title)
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
	panel.custom_minimum_size = Vector2(COLUMNS * (TILE_PX + 18) + 36, 480)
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
	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_menu_button(close_btn, 15, 0, 34)
	close_btn.pressed.connect(func() -> void: dismissed.emit())
	header.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)

	for entry: Dictionary in _entries:
		_grid.add_child(_make_tile(entry))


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
	btn.pressed.connect(func() -> void: item_picked.emit(id))
	col.add_child(panel)

	var name_lbl := Label.new()
	name_lbl.text = str(entry.get("name", id))
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.custom_minimum_size = Vector2(TILE_PX + 6, 0)
	name_lbl.add_theme_font_size_override("font_size", 12)
	var name_col: Color = entry.get("color", Color.WHITE)
	name_lbl.add_theme_color_override("font_color", name_col)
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
