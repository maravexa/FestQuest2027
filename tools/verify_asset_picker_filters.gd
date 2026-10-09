extends Node
## Mounted contract for shared asset-picker filters, responsive layout and lazy-owner lifetime.

const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const ElementsArtPicker = preload("res://mods/iconic_elements/scripts/art_picker.gd")
var failures := 0
var capture_dir := ""


func check(value: bool, message: String) -> void:
	print(("  ok   " if value else "  FAIL ") + message)
	if not value:
		failures += 1


func frames(count: int = 5) -> void:
	for _index: int in count:
		await get_tree().process_frame


func capture(label: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(label + ".png"))


func _ready() -> void:
	if not ProfileGuard.require_isolated("Asset picker filters"):
		get_tree().quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)

	var old_size := get_window().size
	var old_scale := get_window().content_scale_size
	var picker_host := MarginContainer.new()
	picker_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(picker_host)
	var picker := AssetPickerGrid.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picker.pin_filters = true
	picker.use_threads = false
	picker.filter_theme_context = &"tcg_menu"
	picker.configure_catalog([AssetCatalog.AssetType.CUTSCENE, AssetCatalog.AssetType.THEME],
		[AssetCatalog.Source.SHARED, AssetCatalog.Source.ICONS_TCG], false)
	picker_host.add_child(picker)
	await verify_geometry(picker, Vector2i(1024, 600), false, "asset-picker-floor")

	check(picker._type_opt is ThemedDropdown and picker._type_opt.theme_context == &"tcg_menu"
		and picker._source_opt is ThemedDropdown and picker._category_opt is ThemedDropdown,
		"all selector domains use context-bound ThemedDropdown controls")
	var theme_index := item_index(picker._type_opt, AssetCatalog.AssetType.THEME)
	check(theme_index >= 0, "type selector retains stable AssetType item IDs")
	if theme_index >= 0:
		picker._type_opt.selected = theme_index
		picker._type_opt.item_selected.emit(theme_index)
	check(picker._query.types == [AssetCatalog.AssetType.THEME],
		"type selection updates query by stable ID")
	var source_index := item_index(picker._source_opt, AssetCatalog.Source.ICONS_TCG)
	if source_index >= 0:
		picker._source_opt.selected = source_index
		picker._source_opt.item_selected.emit(source_index)
	check(picker._query.sources == [AssetCatalog.Source.ICONS_TCG],
		"source selection updates query by stable ID")

	# Search/filter rebuilds replace cells but never erase the consumer-owned selected path.
	var all_type_index := item_index(picker._type_opt, -1)
	var all_source_index := item_index(picker._source_opt, -1)
	picker._type_opt.item_selected.emit(all_type_index)
	picker._source_opt.item_selected.emit(all_source_index)
	check(not picker._cells.is_empty(), "configured catalogue supplies rows before search filtering")
	picker.set_selected_path("res://fixture/selection.png")
	var search_text: String = picker._cells[0].entry.name
	picker._search_edit.text = search_text
	picker._search_edit.text_changed.emit(search_text)
	check(picker._query.search == search_text and not picker._cells.is_empty(),
		"search signal updates the query and retains matching rows")
	picker._search_edit.text = "no-such-asset-filter-fixture"
	picker._search_edit.text_changed.emit(picker._search_edit.text)
	check(picker._selected_path == "res://fixture/selection.png" and picker._cells.is_empty(),
		"empty filter result preserves the pending selection without data loss")
	picker._search_edit.text = ""
	picker._search_edit.text_changed.emit("")
	# Exercise all four fields in the narrow allocation before a smaller runtime scope removes two.
	await verify_geometry(picker, Vector2i(600, 900), true, "asset-picker-narrow")
	var old_type_dropdown: ThemedDropdown = picker._type_opt
	old_type_dropdown._show_custom_popup()
	await get_tree().process_frame
	var popup_ref: WeakRef = weakref(old_type_dropdown._custom_root)
	check(old_type_dropdown._custom_popup_open and popup_ref.get_ref() != null,
		"selector popup mounts under its owning dropdown")
	# Reconfigure to one type/source: absent domains must not leave stale widget references behind.
	picker.configure_catalog([AssetCatalog.AssetType.THEME], [AssetCatalog.Source.SHARED], false)
	await frames()
	check(picker._type_opt == null and picker._source_opt == null
		and picker._category_opt != null and picker._search_edit != null
		and picker._selected_path == "res://fixture/selection.png",
		"reconfigure removes stale optional-domain controls without losing required filters")
	check(popup_ref.get_ref() == null and not is_instance_valid(old_type_dropdown),
		"rebuilding a picker retires the old selector popup with its owner")

	# Real derived consumer: Elements appends Upload to the same axis-neutral bar and binds the
	# context explicitly, without assuming the old HBox subtype.
	var elements_picker := ElementsArtPicker.new()
	elements_picker.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	elements_picker.size = Vector2(560, 320)
	add_child(elements_picker)
	await frames()
	check(elements_picker._upload_button != null
		and elements_picker._upload_button.get_parent() == elements_picker._filter_bar
		and elements_picker.filter_theme_context == &"tcg_menu",
		"Elements art picker extends the responsive shared filter bar")
	elements_picker.queue_free()
	await frames()

	# Base ImagePickerGrid lifetime: queued lazy work must not retain either a popup owner or cells.
	var popup_owner := Control.new()
	add_child(popup_owner)
	var image_picker := ImagePickerGrid.new()
	image_picker.use_threads = false
	image_picker.configure(["res://assets/element_symbols/"], "", "fixture", false)
	popup_owner.add_child(image_picker)
	await get_tree().process_frame
	check(not image_picker._cells.is_empty() and image_picker._loader.pending() > 0,
		"base image picker queues real lazy thumbnail work")
	var owner_ref: WeakRef = weakref(image_picker)
	var cell_ref: WeakRef = weakref(image_picker._cells[0].button)
	popup_owner.queue_free()
	await frames(8)
	check(owner_ref.get_ref() == null and cell_ref.get_ref() == null,
		"closing a picker owner retires cells and queued thumbnail callbacks safely")

	picker_host.queue_free()
	get_window().size = old_size
	get_window().content_scale_size = old_scale
	await frames()
	print("ASSET PICKER FILTERS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func verify_geometry(picker: AssetPickerGrid, logical_size: Vector2i, narrow: bool,
		capture_name: String) -> void:
	get_window().size = logical_size
	get_window().content_scale_size = logical_size
	await frames(8)
	var viewport_rect := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	check(viewport_rect.size == Vector2(logical_size), "%s logical viewport applied" % capture_name)
	check(picker._filter_bar.vertical == narrow, "%s uses the expected filter-bar axis" % capture_name)
	check(viewport_rect.encloses(picker._filter_bar.get_global_rect()),
		"%s keeps the complete filter bar inside the viewport" % capture_name)
	var prior: Control = null
	for control: Control in [picker._type_opt, picker._source_opt, picker._category_opt, picker._search_edit]:
		if control != null:
			check(picker._filter_bar.get_global_rect().encloses(control.get_global_rect()),
				"%s contains %s" % [capture_name, control.get_class()])
			if prior != null:
				check((prior.get_global_rect().end.y <= control.get_global_rect().position.y) if narrow
					else (prior.get_global_rect().end.x <= control.get_global_rect().position.x),
					"%s keeps adjacent filter controls separate" % capture_name)
			prior = control
	if picker.get_grid_scroll_container() != null:
		check(viewport_rect.encloses(picker.get_grid_scroll_container().get_global_rect()),
			"%s keeps thumbnail scrolling inside the viewport" % capture_name)
	await capture(capture_name)


func item_index(dropdown: OptionButton, item_id: int) -> int:
	for index: int in dropdown.item_count:
		if dropdown.get_item_id(index) == item_id:
			return index
	return -1
