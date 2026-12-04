## MapMakerEditor — a standalone title-screen dev tool for designing overworld + island maps.
##
## The left panel chooses a SPAWN TYPE (Island / Infinite / Procedural Overworld / Blank) and exposes
## that type's authored parameters — island template + peak/ocean/islands/portal knobs, or the infinite
## map's height/size/biome table — plus a layer-toggle group that switches preview channels on and off.
## The right panel is a live BIRD'S-EYE preview rasterised straight from the pure field providers
## (MapPreview), re-rendered on every edit, so the designer sees exactly what the streamed world will
## build before committing. "Travel" boots the overworld straight onto the designed map; everything is
## encoded into the map id (IslandGenConfig / MapGenConfig), so a save reconstructs it verbatim.
class_name MapMakerEditor
extends Control

signal closed

const OVERWORLD_SCENE: String = "res://ff27/scenes/overworld.tscn"
const PREVIEW_RES: int = 220   # rasterised square preview resolution (px); re-rendered per edit

# Spawn types.
const TYPE_ISLAND: int = 0
const TYPE_INFINITE: int = 1
const TYPE_OVERWORLD: int = 2
const TYPE_BLANK: int = 3
const TYPE_NAMES: Array[String] = ["Island", "Infinite", "Procedural Overworld", "Blank"]

var _spawn_type: int = TYPE_ISLAND
var _seed: int = 0
var _layers: int = MapPreview.LAYER_ALL
var _island_cfg: IslandGenConfig = null
var _infinite_cfg: MapGenConfig = null

# UI refs.
var _controls_box: VBoxContainer = null
var _preview_rect: TextureRect = null
var _preview_note: Label = null
var _id_label: Label = null
var _seed_edit: LineEdit = null


## Drop-in overlay over the host (the title screen), on a high CanvasLayer that updates while paused.
static func open_for(host: Node) -> MapMakerEditor:
	var editor: MapMakerEditor = (load("res://shared/ui/map_maker/map_maker_editor.tscn") as PackedScene).instantiate() as MapMakerEditor
	var layer := CanvasLayer.new()
	layer.name = "MapMakerEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_seed = randi() % 1000000000
	_island_cfg = IslandGenConfig.new(_seed)
	_infinite_cfg = MapGenConfig.new(_seed)
	_build_ui()
	_rebuild_controls()
	_refresh_preview()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close_pressed()


# ── Chrome ───────────────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.72)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 28
	frame.offset_top = 28
	frame.offset_right = -28
	frame.offset_bottom = -28
	MenuStyle.apply_popup_panel(frame)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	col.add_child(_build_top_bar())
	col.add_child(HSeparator.new())
	col.add_child(_build_body())
	col.add_child(HSeparator.new())
	col.add_child(_build_bottom_bar())


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)

	var title := Label.new()
	title.text = "MAP MAKER"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	bar.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "design overworld + island maps"
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(subtitle)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_menu_button(close_btn, 16, 140, 36)
	close_btn.pressed.connect(_on_close_pressed)
	bar.add_child(close_btn)
	return bar


func _build_body() -> Control:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Left: scrollable controls.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(360, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)

	_controls_box = VBoxContainer.new()
	_controls_box.add_theme_constant_override("separation", 6)
	_controls_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_controls_box)

	# Right: preview.
	body.add_child(_build_preview_panel())
	return body


func _build_preview_panel() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(440, 440)
	MenuStyle.apply_popup_panel(frame, Color(0.35, 0.4, 0.5, 0.6))
	frame.clip_contents = true
	col.add_child(frame)

	_preview_rect = TextureRect.new()
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_preview_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_preview_rect)

	_preview_note = Label.new()
	_preview_note.add_theme_color_override("font_color", Color(0.7, 0.75, 0.82))
	_preview_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_preview_note)

	col.add_child(_build_legend())
	return col


func _build_legend() -> Control:
	var legend := Label.new()
	legend.text = "Markers — gold: docks   red: fort   green: hills   cyan: spawn   purple: islet portals"
	legend.add_theme_font_size_override("font_size", 12)
	legend.add_theme_color_override("font_color", Color(0.6, 0.64, 0.72))
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return legend


func _build_bottom_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)

	_id_label = Label.new()
	_id_label.add_theme_color_override("font_color", Color(0.75, 0.85, 0.7))
	_id_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_id_label)

	var portal_note := Label.new()
	portal_note.text = "Travel boots the overworld onto this map."
	portal_note.add_theme_color_override("font_color", Color(0.6, 0.64, 0.72))
	bar.add_child(portal_note)

	var travel_btn := Button.new()
	travel_btn.text = "Travel to this map"
	MenuStyle.style_start_button(travel_btn)
	travel_btn.custom_minimum_size = Vector2(200, 44)
	travel_btn.pressed.connect(_on_travel_pressed)
	bar.add_child(travel_btn)
	return bar


# ── Left-panel controls (rebuilt on spawn-type change) ─────────────────────────────────────────────

func _rebuild_controls() -> void:
	for child: Node in _controls_box.get_children():
		child.queue_free()

	_add_section("Spawn type")
	var type_opt := ThemedDropdown.make()
	for i: int in range(TYPE_NAMES.size()):
		type_opt.add_item(TYPE_NAMES[i], i)
	type_opt.selected = _spawn_type
	type_opt.item_selected.connect(_on_spawn_type_selected)
	_controls_box.add_child(type_opt)

	_add_section("Seed")
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 6)
	_seed_edit = LineEdit.new()
	_seed_edit.text = str(_seed)
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.text_submitted.connect(_on_seed_submitted)
	seed_row.add_child(_seed_edit)
	var reroll := Button.new()
	reroll.text = "🎲 Reroll"
	MenuStyle.style_menu_button(reroll, 15, 110, 32)
	reroll.pressed.connect(_on_reroll_seed)
	seed_row.add_child(reroll)
	_controls_box.add_child(seed_row)

	match _spawn_type:
		TYPE_ISLAND:
			_build_island_controls()
		TYPE_INFINITE:
			_build_infinite_controls()
		_:
			_add_info("This type has no tunable parameters — it generates from the seed alone. Use Travel to view it in-engine.")

	_add_section("Preview layers")
	_add_layer_toggle("Biomes", MapPreview.LAYER_BIOME)
	_add_layer_toggle("Hillshade (height)", MapPreview.LAYER_HEIGHT)
	_add_layer_toggle("Water", MapPreview.LAYER_WATER)
	_add_layer_toggle("Structures", MapPreview.LAYER_STRUCTURES)
	_add_layer_toggle("Scatter density", MapPreview.LAYER_SCATTER)


func _build_island_controls() -> void:
	_add_section("Island layout")
	_add_cycle("Template", IslandGenConfig.TEMPLATE_NAMES[_island_cfg.template_index], _cycle_island_field.bind("template"))
	_add_cycle("Island size", IslandGenConfig.SIZE_NAMES[_island_cfg.size_preset], _cycle_island_field.bind("size"))
	_add_cycle("Peak height", IslandGenConfig.PEAK_NAMES[_island_cfg.peak_preset], _cycle_island_field.bind("peak"))
	_add_cycle("Erosion", IslandGenConfig.EROSION_NAMES[_island_cfg.erosion_preset], _cycle_island_field.bind("erosion"))
	_add_cycle("Climate", IslandGenConfig.CLIMATE_NAMES[_island_cfg.climate_preset], _cycle_island_field.bind("climate"))
	_add_cycle("Ocean depth", IslandGenConfig.OCEAN_NAMES[_island_cfg.ocean_preset], _cycle_island_field.bind("ocean"))
	_add_cycle("Ocean islands", IslandGenConfig.ISLANDS_NAMES[_island_cfg.islands_preset], _cycle_island_field.bind("islands"))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := Label.new()
	lbl.text = "Islet portals (0 = seed default)"
	lbl.custom_minimum_size = Vector2(220, 0)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.92))
	row.add_child(lbl)
	var spin := SpinBox.new()
	spin.min_value = 0
	spin.max_value = IslandGenConfig.MAX_PORTALS
	spin.value = _island_cfg.portal_count
	spin.value_changed.connect(_on_portal_count_changed)
	row.add_child(spin)
	_controls_box.add_child(row)


func _build_infinite_controls() -> void:
	_add_section("Infinite world")
	_add_cycle("Terrain height", MapGenConfig.HEIGHT_NAMES[_infinite_cfg.height_preset], _cycle_infinite_field.bind("height"))
	_add_cycle("Biome size", MapGenConfig.SIZE_NAMES[_infinite_cfg.size_preset], _cycle_infinite_field.bind("size"))

	_add_section("Biome table (click to add / remove)")
	for territory: int in BiomeData.all_biomes():
		var on: bool = _infinite_cfg.biome_enabled(territory)
		var biome_name: String = String(ZoneData.TERRITORY_NAMES.get(territory, "Biome %d" % territory))
		var btn := Button.new()
		btn.text = "%s  %s" % ["☑" if on else "☐", biome_name]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		MenuStyle.style_menu_button(btn, 14, 300, 28)
		btn.pressed.connect(_on_toggle_infinite_biome.bind(territory))
		_controls_box.add_child(btn)


# ── Small control builders ─────────────────────────────────────────────────────────────────────────

func _add_section(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.72, 0.4))
	_controls_box.add_child(_spacer(6))
	_controls_box.add_child(lbl)


func _add_info(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	_controls_box.add_child(lbl)


## A labeled value with a "◀ value ▶"-style cycle button bound to `cb` (a bound Callable taking no args).
func _add_cycle(label_text: String, value: String, cb: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(150, 0)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.92))
	row.add_child(lbl)
	var btn := Button.new()
	btn.text = "%s  ▶" % value
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.style_menu_button(btn, 15, 160, 32)
	btn.pressed.connect(cb)
	row.add_child(btn)
	_controls_box.add_child(row)


func _add_layer_toggle(label_text: String, bit: int) -> void:
	var cb := CheckBox.new()
	cb.text = label_text
	cb.button_pressed = (_layers & bit) != 0
	cb.toggled.connect(_on_layer_toggled.bind(bit))
	_controls_box.add_child(cb)


func _spacer(h: int) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	return s


# ── Edit callbacks ───────────────────────────────────────────────────────────────────────────────

func _on_spawn_type_selected(index: int) -> void:
	_spawn_type = index
	_rebuild_controls()
	_refresh_preview()


func _on_reroll_seed() -> void:
	_set_seed(randi() % 1000000000)


func _on_seed_submitted(text: String) -> void:
	var t: String = text.strip_edges()
	_set_seed(int(t) if t.is_valid_int() else _seed)


func _set_seed(value: int) -> void:
	_seed = value
	_island_cfg.seed_value = value
	_infinite_cfg.seed_value = value
	if _seed_edit != null:
		_seed_edit.text = str(value)
	_refresh_preview()


func _cycle_island_field(key: String) -> void:
	match key:
		"template":
			_island_cfg.template_index = (_island_cfg.template_index + 1) % IslandGenConfig.TEMPLATE_NAMES.size()
		"peak":
			_island_cfg.peak_preset = (_island_cfg.peak_preset + 1) % IslandGenConfig.PEAK_NAMES.size()
		"ocean":
			_island_cfg.ocean_preset = (_island_cfg.ocean_preset + 1) % IslandGenConfig.OCEAN_NAMES.size()
		"islands":
			_island_cfg.islands_preset = (_island_cfg.islands_preset + 1) % IslandGenConfig.ISLANDS_NAMES.size()
		"size":
			_island_cfg.size_preset = (_island_cfg.size_preset + 1) % IslandGenConfig.SIZE_NAMES.size()
		"erosion":
			_island_cfg.erosion_preset = (_island_cfg.erosion_preset + 1) % IslandGenConfig.EROSION_NAMES.size()
		"climate":
			_island_cfg.climate_preset = (_island_cfg.climate_preset + 1) % IslandGenConfig.CLIMATE_NAMES.size()
	_rebuild_controls()
	_refresh_preview()


func _on_portal_count_changed(value: float) -> void:
	_island_cfg.portal_count = int(round(value))
	_refresh_preview()


func _cycle_infinite_field(key: String) -> void:
	match key:
		"height":
			_infinite_cfg.height_preset = (_infinite_cfg.height_preset + 1) % MapGenConfig.HEIGHT_NAMES.size()
		"size":
			_infinite_cfg.size_preset = (_infinite_cfg.size_preset + 1) % MapGenConfig.SIZE_NAMES.size()
	_rebuild_controls()
	_refresh_preview()


func _on_toggle_infinite_biome(territory: int) -> void:
	_infinite_cfg.toggle_biome(territory)
	_rebuild_controls()
	_refresh_preview()


func _on_layer_toggled(pressed: bool, bit: int) -> void:
	if pressed:
		_layers |= bit
	else:
		_layers &= ~bit
	_refresh_preview()


# ── Preview + commit ───────────────────────────────────────────────────────────────────────────────

func _refresh_preview() -> void:
	var map_id: StringName = _current_map_id()
	_id_label.text = "Map id:  %s" % String(map_id)

	var img: Image = null
	match _spawn_type:
		TYPE_ISLAND:
			img = MapPreview.render_island(_island_cfg, PREVIEW_RES, _layers)
			_preview_note.text = "Bird's-eye view — North is up. Island + surrounding ocean."
		TYPE_INFINITE:
			img = MapPreview.render_infinite(_infinite_cfg, PREVIEW_RES, _layers)
			_preview_note.text = "Bird's-eye view of a window onto the endless biome world."
		_:
			_preview_note.text = "No rasterised preview for the %s type — Travel to view it in-engine." % TYPE_NAMES[_spawn_type]

	if img != null:
		_preview_rect.texture = ImageTexture.create_from_image(img)
		_preview_rect.visible = true
	else:
		_preview_rect.texture = null
		_preview_rect.visible = false


func _current_map_id() -> StringName:
	match _spawn_type:
		TYPE_ISLAND:
			return ProceduralMapRegistry.make_island_id_for(_island_cfg)
		TYPE_INFINITE:
			return ProceduralMapRegistry.make_infinite_id_for(_infinite_cfg)
		TYPE_OVERWORLD:
			return ProceduralMapRegistry.make_overworld_id(_seed)
		_:
			return ProceduralMapRegistry.make_blank_id(_seed)


func _on_travel_pressed() -> void:
	OverworldBootParams.initial_map_id = _current_map_id()
	# The overlay lives on the root viewport (not under the title scene), so changing scenes would NOT
	# free it — tear it down explicitly, then boot the overworld onto the designed map.
	var tree: SceneTree = get_tree()
	_free_overlay()
	LoadingScreen.boot_overworld(tree,OVERWORLD_SCENE)


func _on_close_pressed() -> void:
	closed.emit()
	_free_overlay()


## Frees the whole overlay (the CanvasLayer wrapper open_for() created, or just self if launched bare).
func _free_overlay() -> void:
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
