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
var _scroll: ScrollContainer
const TILE_MIN_WIDTH := 172.0
const TILE_GAP := 10.0
const ACTIVE_PREVIEW_BUDGET := 8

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
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_grid = GridContainer.new()
	# Start at one so child minimum sizes cannot force the popup wide before its first layout pass.
	_grid.columns = 1
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_scroll.add_child(_grid)
	resized.connect(_refresh_layout)
	visibility_changed.connect(func() -> void: call_deferred("_refresh_active_previews"))
	_scroll.get_v_scroll_bar().value_changed.connect(func(_value: float) -> void: call_deferred("_refresh_active_previews"))
	_build_tiles()
	call_deferred("_refresh_layout")

func _build_tiles() -> void:
	_add_tile(&"", automatic_label, Library.load_by_id(str(automatic_id), context), current_id == &"")
	_add_tile(&"__none__", "None", null, current_id == &"__none__")
	var seen: Dictionary = {}
	for entry: Dictionary in Library.effective_entries(context):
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
	# Picker tiles are budget-owned; prevent _ready() from allocating an emitter before the first
	# viewport visibility pass. Standalone profile buttons retain their live-preview default.
	tile.set_preview_active(false)
	tile.set_meta("search", (label + " " + str(id)).to_lower())
	tile.pressed.connect(func() -> void: preset_selected.emit(id))
	_grid.add_child(tile)
	_tiles.append(tile)
	tile.visibility_changed.connect(func() -> void: call_deferred("_refresh_active_previews"))

func _filter(value: String) -> void:
	var needle := value.strip_edges().to_lower()
	for tile: Button in _tiles:
		tile.visible = needle.is_empty() or needle in str(tile.get_meta("search", ""))
	call_deferred("_refresh_active_previews")

func _refresh_layout() -> void:
	if _grid == null:
		return
	_grid.columns = maxi(1, int(floor((maxf(1.0, size.x) + TILE_GAP) / (TILE_MIN_WIDTH + TILE_GAP))))
	call_deferred("_refresh_active_previews")

func _refresh_active_previews() -> void:
	if _scroll == null or not is_inside_tree():
		return
	var viewport_rect := _scroll.get_global_rect().grow(TILE_MIN_WIDTH * 0.35)
	var active := 0
	for tile: Button in _tiles:
		var should_activate := tile.is_visible_in_tree() and active < ACTIVE_PREVIEW_BUDGET \
			and viewport_rect.intersects(tile.get_global_rect())
		if should_activate:
			active += 1
		if tile.has_method("set_preview_active"):
			tile.call("set_preview_active", should_activate)
