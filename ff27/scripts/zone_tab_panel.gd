## ZoneTabPanel — the Dev Menu's "Zone" tab: the live editor for ZoneProfiles. Pick a
## territory, then tune everything the procedural generation reads from it:
##
##   • zone variables — fog tint (colour picker) and fog density scale (slider), applied
##     live when the player is standing in the edited territory;
##   • the 8-layer vegetation table — per layer, the species list with each entry's
##     weight (share of the layer, shown as a computed %), density (how much of it
##     grows) and cluster slider ("Space out ↔ Cluster", driving the seed-spread
##     radius); species can be added and removed per layer;
##   • "Paint zone borders" — arms the Zone painter with the selected territory; and
##   • "Regenerate vegetation" — re-runs the (deterministic) succession with the edited
##     profiles, which is exactly what the next launch will build.
##
## Edits mutate ZoneProfiles.active() in place and mark the store edited, so "Save to
## Core" persists them through the build-layout pipeline. Every control is focus-less so
## the Tab key keeps toggling the palette (the dev-menu invariant).
class_name ZoneTabPanel
extends ScrollContainer

## Slider range for the fog density scale. Floored at 0.25 in the UI, but keep edits at
## or above 0.5 unless the vegetation cull boundary is retuned (see DayNightCycle).
const FOG_SCALE_MIN: float = 0.25
const FOG_SCALE_MAX: float = 4.0

var _controller: BuildModeController = null
var _territory: int = ZoneData.Territory.PINEFROST_MOUNTAIN

var _territory_select: OptionButton = null
## Sorted territory ids, indexed by the selector's option index.
var _territory_ids: Array[int] = []
var _fog_color: ColorPickerButton = null
var _fog_scale: HSlider = null
var _fog_scale_value: Label = null
var _layers_box: VBoxContainer = null
var _structures_box: VBoxContainer = null

## Selectable species for the layer tables: every registry asset tagged vegetation.
var _species_ids: Array[StringName] = []
var _species_names: Array[String] = []

## Selectable structures for the structures table (the building landmarks catalogue).
var _structure_ids: Array[StringName] = []
var _structure_names: Array[String] = []


func setup(controller: BuildModeController) -> void:
	_controller = controller
	name = "Zone"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_collect_species()
	_collect_structures()
	_build_static_ui()
	visibility_changed.connect(_on_visibility_changed)
	_rebuild()


func _on_visibility_changed() -> void:
	# The profiles may have been restored / cleared behind this UI (map swap, layout
	# load) — rebuild from the live store every time the tab comes back into view.
	if visible:
		_rebuild()


func _collect_species() -> void:
	_species_ids.clear()
	_species_names.clear()
	for entry: Dictionary in SceneAssetRegistry.ASSETS:
		if StringName(entry.get("subtype", &"")) == SceneAssetRegistry.SUBTYPE_VEGETATION \
				or StringName(entry.get("subtype", &"")) == SceneAssetRegistry.SUBTYPE_STONE:
			_species_ids.append(StringName(entry.id))
			_species_names.append(String(entry.name))


func _collect_structures() -> void:
	_structure_ids.clear()
	_structure_names.clear()
	for entry: Dictionary in ZoneProfiles.STRUCTURE_CATALOG:
		_structure_ids.append(StringName(entry.get("id", &"")))
		_structure_names.append(String(entry.get("name", "")))


## Builds the chrome that survives territory switches; _rebuild() fills the data.
func _build_static_ui() -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)
	add_child(col)

	# Territory selector row.
	var select_row := HBoxContainer.new()
	select_row.add_theme_constant_override("separation", 10)
	col.add_child(select_row)
	select_row.add_child(_make_label("Territory:", 16, Color.WHITE))
	_territory_select = ThemedDropdown.new()
	_territory_select.focus_mode = Control.FOCUS_NONE
	_territory_select.add_theme_font_size_override("font_size", 15)
	_territory_ids.clear()
	var keys: Array = ZoneData.TERRITORY_NAMES.keys()
	keys.sort()
	for territory: int in keys:
		_territory_ids.append(territory)
		_territory_select.add_item(String(ZoneData.TERRITORY_NAMES[territory]))
	_territory_select.item_selected.connect(_on_territory_selected)
	select_row.add_child(_territory_select)

	var paint_button := Button.new()
	paint_button.text = "🖌  Paint zone borders"
	paint_button.tooltip_text = "Arm the Zone painter with this territory and brush its borders onto the map"
	paint_button.focus_mode = Control.FOCUS_NONE
	paint_button.add_theme_font_size_override("font_size", 15)
	paint_button.pressed.connect(_on_paint_borders)
	select_row.add_child(paint_button)

	var regen_button := Button.new()
	regen_button.text = "🌱  Regenerate vegetation"
	regen_button.tooltip_text = "Re-run the succession scatter with the edited tables (deterministic — this is what the next launch builds)"
	regen_button.focus_mode = Control.FOCUS_NONE
	regen_button.add_theme_font_size_override("font_size", 15)
	regen_button.pressed.connect(_on_regenerate)
	select_row.add_child(regen_button)

	# Zone variables (fog) row.
	col.add_child(_make_label("Zone Variables", 15, Color(0.55, 0.8, 0.95)))
	var fog_row := HBoxContainer.new()
	fog_row.add_theme_constant_override("separation", 10)
	col.add_child(fog_row)
	fog_row.add_child(_make_label("Fog tint:", 14, Color(0.85, 0.85, 0.9)))
	_fog_color = ColorPickerButton.new()
	_fog_color.focus_mode = Control.FOCUS_NONE
	_fog_color.custom_minimum_size = Vector2(64, 28)
	_fog_color.edit_alpha = false
	_fog_color.color_changed.connect(_on_fog_color_changed)
	fog_row.add_child(_fog_color)
	fog_row.add_child(_make_label("Fog density scale:", 14, Color(0.85, 0.85, 0.9)))
	_fog_scale = HSlider.new()
	_fog_scale.focus_mode = Control.FOCUS_NONE
	_fog_scale.min_value = FOG_SCALE_MIN
	_fog_scale.max_value = FOG_SCALE_MAX
	_fog_scale.step = 0.05
	_fog_scale.custom_minimum_size = Vector2(220, 0)
	_fog_scale.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fog_scale.value_changed.connect(_on_fog_scale_changed)
	fog_row.add_child(_fog_scale)
	_fog_scale_value = _make_label("1.00×", 14, Color.WHITE)
	fog_row.add_child(_fog_scale_value)

	var fog_note := _make_label(
		"Higher density pulls the fog closer. Keep it ≥ 0.5 or the vegetation cull boundary sits in clear air.",
		12, Color(0.6, 0.6, 0.65))
	col.add_child(fog_note)
	col.add_child(HSeparator.new())

	# The 9 layer sections (rebuilt per territory).
	_layers_box = VBoxContainer.new()
	_layers_box.add_theme_constant_override("separation", 8)
	col.add_child(_layers_box)

	# Structures table (the biome's landmark buildings), rebuilt per territory.
	col.add_child(HSeparator.new())
	_structures_box = VBoxContainer.new()
	_structures_box.add_theme_constant_override("separation", 4)
	col.add_child(_structures_box)

	var footer := _make_label(
		"Edits apply to this map and persist with 💾 Save to Core. Weight = share of the layer; density = how much grows; the cluster slider runs Space out ← → Cluster.",
		12, Color(0.6, 0.6, 0.65))
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(footer)


## Refills every data-bearing control from ZoneProfiles.active() for the selected territory.
func _rebuild() -> void:
	if _territory_select == null:
		return
	var index: int = _territory_ids.find(_territory)
	if index >= 0:
		_territory_select.select(index)
	_fog_color.color = ZoneProfiles.fog_tint(_territory)
	_fog_scale.set_value_no_signal(ZoneProfiles.fog_density_scale(_territory))
	_fog_scale_value.text = "%.2f×" % _fog_scale.value
	_rebuild_layers()
	_rebuild_structures()


func _rebuild_layers() -> void:
	for child: Node in _layers_box.get_children():
		child.queue_free()
	for layer: int in range(ZoneProfiles.LAYER_COUNT):
		_layers_box.add_child(_build_layer_section(layer))


## The structures section: header + a row per structure entry + the add button. Mirrors a layer
## section (selector + weight + remove), but draws from the building catalogue instead of species.
func _rebuild_structures() -> void:
	if _structures_box == null:
		return
	for child: Node in _structures_box.get_children():
		child.queue_free()

	_structures_box.add_child(_make_label("Structures — biome landmarks (linked by roads)",
		15, Color(0.95, 0.8, 0.55)))

	var entries: Array = ZoneProfiles.structures(_territory)
	var total_weight: float = 0.0
	for entry: Dictionary in entries:
		total_weight += maxf(0.0, float(entry.get("weight", 1.0)))

	if entries.is_empty():
		_structures_box.add_child(_make_label("    (no structures spawn in this biome)",
			13, Color(0.6, 0.6, 0.65)))

	for entry: Dictionary in entries:
		_structures_box.add_child(_build_structure_row(entry, total_weight))

	var add_button := Button.new()
	add_button.text = "+ Add structure"
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.add_theme_font_size_override("font_size", 13)
	add_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_button.pressed.connect(_on_add_structure)
	_structures_box.add_child(add_button)


## One structure row: building selector, weight (+ computed % of the table), remove button. The
## widgets mutate `entry` (a live Dictionary inside ZoneProfiles.active()) in place.
func _build_structure_row(entry: Dictionary, total_weight: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var select := ThemedDropdown.new()
	select.focus_mode = Control.FOCUS_NONE
	select.add_theme_font_size_override("font_size", 13)
	var selected: int = -1
	for i: int in range(_structure_ids.size()):
		select.add_item(_structure_names[i])
		if _structure_ids[i] == StringName(entry.get("structure_id", &"")):
			selected = i
	if selected >= 0:
		select.select(selected)
	select.item_selected.connect(_on_structure_selected.bind(entry))
	row.add_child(select)

	var weight := SpinBox.new()
	weight.focus_mode = Control.FOCUS_NONE
	weight.min_value = 0.1
	weight.max_value = 10.0
	weight.step = 0.1
	weight.value = float(entry.get("weight", 1.0))
	weight.tooltip_text = "Weight — this structure's share of the biome's structures"
	weight.get_line_edit().focus_mode = Control.FOCUS_CLICK
	weight.value_changed.connect(_on_structure_weight_changed.bind(entry))
	row.add_child(weight)

	var percent: float = 0.0
	if total_weight > 0.0:
		percent = maxf(0.0, float(entry.get("weight", 1.0))) / total_weight * 100.0
	row.add_child(_make_label("%d%%" % int(round(percent)), 13, Color(0.75, 0.75, 0.8)))

	var remove := Button.new()
	remove.text = "✕"
	remove.focus_mode = Control.FOCUS_NONE
	remove.tooltip_text = "Remove this structure from the biome"
	remove.pressed.connect(_on_remove_structure.bind(entry))
	row.add_child(remove)
	return row


## One layer section: header + a row per species entry + the add button.
func _build_layer_section(layer: int) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 4)
	var entries: Array = ZoneProfiles.layer_entries(_territory, layer)

	var header := _make_label("Layer %d — %s" % [layer + 1, ZoneProfiles.LAYER_NAMES[layer]],
		15, Color(0.55, 0.8, 0.95))
	section.add_child(header)

	var total_weight: float = 0.0
	for entry: Dictionary in entries:
		total_weight += maxf(0.0, float(entry.get("weight", 1.0)))

	for entry: Dictionary in entries:
		section.add_child(_build_entry_row(layer, entry, total_weight))

	if layer == ZoneProfiles.LAYER_VINES and entries.is_empty():
		section.add_child(_make_label("    (no vines in this territory)", 13, Color(0.6, 0.6, 0.65)))

	var add_button := Button.new()
	add_button.text = "+ Add species"
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.add_theme_font_size_override("font_size", 13)
	add_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_button.pressed.connect(_on_add_species.bind(layer))
	section.add_child(add_button)
	section.add_child(HSeparator.new())
	return section


## One species row: selector, weight (+ computed % of layer), density and cluster
## sliders, remove button. The widgets mutate `entry` (a live Dictionary inside
## ZoneProfiles.active()) in place.
func _build_entry_row(layer: int, entry: Dictionary, total_weight: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	if layer == ZoneProfiles.LAYER_VINES:
		# Vines are a pseudo-species (no ground scene) — the system grows them on layer
		# 0–2 plants; only their density (sprout chance) and cluster (link reach) tune.
		row.add_child(_make_label("Vine", 14, Color.WHITE))
	else:
		var species := ThemedDropdown.new()
		species.focus_mode = Control.FOCUS_NONE
		species.add_theme_font_size_override("font_size", 13)
		var selected: int = -1
		for i: int in range(_species_ids.size()):
			species.add_item(_species_names[i])
			if _species_ids[i] == StringName(entry.get("asset_id", &"")):
				selected = i
		if selected >= 0:
			species.select(selected)
		species.item_selected.connect(_on_entry_species_selected.bind(entry))
		row.add_child(species)

	var weight := SpinBox.new()
	weight.focus_mode = Control.FOCUS_NONE
	weight.min_value = 0.1
	weight.max_value = 10.0
	weight.step = 0.1
	weight.value = float(entry.get("weight", 1.0))
	weight.tooltip_text = "Weight — this species' share of the layer"
	weight.get_line_edit().focus_mode = Control.FOCUS_CLICK
	weight.value_changed.connect(_on_entry_weight_changed.bind(entry))
	row.add_child(weight)

	var percent: float = 0.0
	if total_weight > 0.0:
		percent = maxf(0.0, float(entry.get("weight", 1.0))) / total_weight * 100.0
	row.add_child(_make_label("%d%%" % int(round(percent)), 13, Color(0.75, 0.75, 0.8)))

	row.add_child(_make_label("Density", 13, Color(0.75, 0.75, 0.8)))
	row.add_child(_make_entry_slider(entry, "density"))

	row.add_child(_make_label("Space out", 13, Color(0.75, 0.75, 0.8)))
	row.add_child(_make_entry_slider(entry, "cluster"))
	row.add_child(_make_label("Cluster", 13, Color(0.75, 0.75, 0.8)))

	var remove := Button.new()
	remove.text = "✕"
	remove.focus_mode = Control.FOCUS_NONE
	remove.tooltip_text = "Remove this species from the layer"
	remove.pressed.connect(_on_remove_species.bind(layer, entry))
	row.add_child(remove)
	return row


## A 0–1 slider bound to one float field of a live entry Dictionary.
func _make_entry_slider(entry: Dictionary, field: String) -> HSlider:
	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_NONE
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(120, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.set_value_no_signal(float(entry.get(field, 0.5)))
	slider.value_changed.connect(_on_entry_field_changed.bind(entry, field))
	return slider


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


# ── Callbacks ─────────────────────────────────────────────────────────────────

func _on_territory_selected(index: int) -> void:
	if index >= 0 and index < _territory_ids.size():
		_territory = _territory_ids[index]
		_rebuild()


func _on_fog_color_changed(color: Color) -> void:
	var profile: Dictionary = ZoneProfiles.profile_for(_territory)
	profile["fog_tint"] = color
	ZoneProfiles.mark_edited()
	if _controller:
		_controller.refresh_zone_fog_live()


func _on_fog_scale_changed(value: float) -> void:
	var profile: Dictionary = ZoneProfiles.profile_for(_territory)
	profile["fog_density_scale"] = value
	_fog_scale_value.text = "%.2f×" % value
	ZoneProfiles.mark_edited()
	if _controller:
		_controller.refresh_zone_fog_live()


func _on_entry_species_selected(index: int, entry: Dictionary) -> void:
	if index >= 0 and index < _species_ids.size():
		entry["asset_id"] = _species_ids[index]
		ZoneProfiles.mark_edited()


func _on_entry_weight_changed(value: float, entry: Dictionary) -> void:
	entry["weight"] = value
	ZoneProfiles.mark_edited()
	# Weights change every row's computed % — rebuild the sections to refresh them.
	_rebuild_layers()


func _on_entry_field_changed(value: float, entry: Dictionary, field: String) -> void:
	entry[field] = value
	ZoneProfiles.mark_edited()


func _on_add_species(layer: int) -> void:
	var profile: Dictionary = ZoneProfiles.profile_for(_territory)
	if profile.is_empty():
		return
	var layers: Array = profile.get("layers", [])
	if layer < 0 or layer >= layers.size():
		return
	var asset_id: StringName = ZoneProfiles.VINE_SPECIES if layer == ZoneProfiles.LAYER_VINES \
			else (_species_ids[0] if not _species_ids.is_empty() else &"")
	layers[layer].append({"asset_id": asset_id, "weight": 1.0, "density": 0.4, "cluster": 0.6})
	ZoneProfiles.mark_edited()
	_rebuild_layers()


func _on_remove_species(layer: int, entry: Dictionary) -> void:
	var layers: Array = ZoneProfiles.profile_for(_territory).get("layers", [])
	if layer >= 0 and layer < layers.size():
		layers[layer].erase(entry)
		ZoneProfiles.mark_edited()
		_rebuild_layers()


func _on_structure_selected(index: int, entry: Dictionary) -> void:
	if index >= 0 and index < _structure_ids.size():
		entry["structure_id"] = _structure_ids[index]
		ZoneProfiles.mark_edited()


func _on_structure_weight_changed(value: float, entry: Dictionary) -> void:
	entry["weight"] = value
	ZoneProfiles.mark_edited()
	# Weight changes every row's computed % — rebuild to refresh them.
	_rebuild_structures()


func _on_add_structure() -> void:
	var profile: Dictionary = ZoneProfiles.profile_for(_territory)
	if profile.is_empty():
		return
	# A profile restored from an older layout may predate the structures table — seed an empty one.
	if not profile.has("structures"):
		profile["structures"] = []
	var structure_id: StringName = _structure_ids[0] if not _structure_ids.is_empty() else &""
	profile["structures"].append({"structure_id": structure_id, "weight": 1.0})
	ZoneProfiles.mark_edited()
	_rebuild_structures()


func _on_remove_structure(entry: Dictionary) -> void:
	var structures: Array = ZoneProfiles.structures(_territory)
	structures.erase(entry)
	ZoneProfiles.mark_edited()
	_rebuild_structures()


func _on_paint_borders() -> void:
	if _controller:
		_controller.select_zone_paint(_territory)


func _on_regenerate() -> void:
	if _controller:
		_controller.apply_zone_profile_edits()
