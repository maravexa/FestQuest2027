extends AssetPickerGrid
## Profile-local artwork picker. Core TCG artwork is deliberately not offered here.
var selected_path := ""
var _upload_button: Button

func _init() -> void:
	thumb_size = Vector2(100, 100)
	pin_filters = true
	filter_theme_context = &"tcg_menu"
	configure_catalog([], [], false)

func _row_entries() -> Array[AssetEntry]:
	var result: Array[AssetEntry] = []
	# Profile-local uploads bypass the global asset index so they cannot clutter core
	# editor catalogues or reintroduce an Icons/Minions art dependency.
	if _query.categories.is_empty() and not _upload_dir.is_empty() and DirAccess.dir_exists_absolute(_upload_dir):
		for filename: String in DirAccess.get_files_at(_upload_dir):
			if filename.get_extension().to_lower() != "png":
				continue
			var entry := AssetEntry.new()
			entry.asset_type = AssetCatalog.AssetType.IMAGE
			entry.source = AssetCatalog.Source.MOD
			entry.mod_id = "iconic_elements"
			entry.category = "Uploaded"
			entry.name = filename.get_basename()
			entry.path = _upload_dir.path_join(filename)
			if _query.search.is_empty() or _query.search.to_lower() in entry.name.to_lower():
				result.push_front(entry)
	return result

func _build_header() -> void:
	super._build_header()
	_search_edit.context_menu_enabled = false
	_category_opt.custom_minimum_size.x = 180
	_search_edit.custom_minimum_size.y = 44
	_search_edit.add_theme_font_size_override("font_size", 22)
	var bar := _search_edit.get_parent() as Container
	_upload_button = Button.new()
	_upload_button.name = "UploadButton"
	_upload_button.text = "UPLOAD"
	MenuStyle.style_menu_button(_upload_button, 20, 130, 44)
	MenuStyle.style_navigation_button(_upload_button, MenuStyle.MOD_ORANGE)
	_upload_button.pressed.connect(_on_upload_pressed)
	bar.add_child(_upload_button)

func _highlight() -> void:
	for cell: Dictionary in _cells:
		var button: Button = cell.button
		var selected := not selected_path.is_empty() and str(cell.entry.path) == selected_path
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.06, 0.06, 0.06)
		style.border_color = MenuStyle.POPUP_BORDER_GOLD if selected else Color("555555")
		style.set_border_width_all(3 if selected else 1)
		button.add_theme_stylebox_override("normal", style)

func configure_upload(directory: String, base_name: String, current_path: String = "") -> void:
	_upload_dir = directory
	_upload_base = base_name
	selected_path = current_path

func _on_upload_pressed() -> void:
	super._on_upload_pressed()
	if _file_dialog != null:
		_file_dialog.title = "Upload Iconic Elements Card Art"
		_file_dialog.use_native_dialog = false

func _import_image(src_path: String, base_name: String) -> String:
	if _upload_dir.is_empty():
		return ""
	var image := Image.new()
	if image.load(src_path) != OK or image.is_empty():
		return ""
	# Keep the source ratio. The shared base picker makes square avatars; card illustrations must
	# retain their complete composition under the project's uncropped-art standard.
	var longest := maxi(image.get_width(), image.get_height())
	if longest > 1024:
		var factor := 1024.0 / float(longest)
		image.resize(maxi(1, roundi(image.get_width() * factor)),
			maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var status := DirAccess.make_dir_recursive_absolute(_upload_dir)
	if status != OK:
		return ""
	var destination := _upload_dir.path_join(base_name.validate_filename() + ".png")
	return destination if image.save_png(destination) == OK else ""
