class_name ParticlePresetPicker
extends VBoxContainer
## Filterable, card-grid-style browser of live ParticlePreset profile squares.

signal preset_selected(id: StringName)

const Library = preload("res://shared/util/particle_preset_library.gd")
const ProfileButton = preload("res://shared/ui/particle_profile_button.gd")

var context: StringName = &"core"
var current_id: StringName = &""
var automatic_id: StringName = &""
var automatic_label := "Automatic"
var _search: LineEdit
var _grid: GridContainer
var _tiles: Array[Button] = []

func configure(p_context: StringName, selected_id: StringName, resolved_automatic_id: StringName,
		resolved_automatic_label: String) -> void:
	context = p_context
	current_id = selected_id
	automatic_id = resolved_automatic_id
	automatic_label = resolved_automatic_label

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_search = LineEdit.new()
	_search.placeholder_text = "Search particle profiles…"
	_search.custom_minimum_size.y = 48
	_search.text_changed.connect(_filter)
	add_child(_search)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_grid)
	_build_tiles()

func _build_tiles() -> void:
	_add_tile(&"", automatic_label, Library.load_by_id(str(automatic_id), context), current_id == &"")
	_add_tile(&"__none__", "None", null, current_id == &"__none__")
	var seen: Dictionary = {}
	for entry: Dictionary in Library.entries(context):
		var source: Resource = entry.preset
		var id := StringName(str(source.preset_id))
		if id == &"" or seen.has(id):
			continue
		seen[id] = true
		_add_tile(id, str(source.display_name), source, id == current_id)
	if current_id not in [&"", &"__none__"] and not seen.has(current_id):
		_add_tile(current_id, "Missing · " + str(current_id), null, true)

func _add_tile(id: StringName, label: String, source: Resource, selected: bool) -> void:
	var tile = ProfileButton.new()
	tile.configure(id, label, source, selected)
	tile.set_meta("search", (label + " " + str(id)).to_lower())
	tile.pressed.connect(func() -> void: preset_selected.emit(id))
	_grid.add_child(tile)
	_tiles.append(tile)

func _filter(value: String) -> void:
	var needle := value.strip_edges().to_lower()
	for tile: Button in _tiles:
		tile.visible = needle.is_empty() or needle in str(tile.get_meta("search", ""))
