extends PanelContainer
## Edits detached mod values; the native match receives them on its next start.
signal closed
signal saved
signal faction_editor_requested
signal particle_editor_requested
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Presentation = preload("res://mods/iconic_elements/scripts/ability_presentation.gd")
const SemanticAV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
var _presentation_scope := ""
var _scope_picker: OptionButton
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const Detail = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const ModPopup = preload("res://mods/iconic_elements/scripts/popup.gd")
const ArtPicker = preload("res://mods/iconic_elements/scripts/art_picker.gd")
const Shell = preload("res://shared/ui/editor_workspace.gd")
const EditorRow = preload("res://shared/ui/editor_field_row.gd")
var _sections: Array[Control] = []
const ParticleLibrary = preload("res://shared/util/particle_preset_library.gd")
const ParticleDefaults = preload("res://mods/iconic_elements/scripts/particle_defaults.gd")
const ParticleProfile = preload("res://shared/ui/particle_profile_button.gd")
const ParticlePicker = preload("res://shared/ui/particle_preset_picker.gd")
var catalog
var card_id := ""
var draft: Dictionary = {}
var _initial: Dictionary = {}
var _fields: Dictionary = {}
var _preview: Control
var _status: Label
var _art_picker: Control
var _crop_popup: Control
var _crop_overlay: FocusFramingOverlay
var _crop_slider: HSlider
var _crop_focus: ArtFocus
var _crop_texture: Texture2D
var _shell: Control
var _stat_grid: GridContainer
var _particle_popup: Control

func configure(source, id: String) -> void:
	catalog = source
	card_id = id
	draft = catalog.cards[id].duplicate(true)
	_initial = draft.duplicate(true)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 100
	MenuStyle.apply_black_background(self)
	_shell = Shell.new()
	_shell.theme_context = &"iconic_elements"
	add_child(_shell)
	_shell.top_inset = ProfileBar.BAR_BOTTOM + 12
	_shell.offset_left = 12; _shell.offset_right = -12; _shell.offset_bottom = -12
	_build_shop_layout()
	_shell.set_sections(["Stats & Costs", "Presentation", "Artwork"])
	_shell.section_selected.connect(_show_section)
	_shell.save_requested.connect(_save)
	_shell.back_requested.connect(_request_close)
	_show_section(0)
	var profile_bar := ProfileBar.new()
	profile_bar.game_context = DevCheats.Game.ICONIC_ELEMENTS
	profile_bar.exit_action = _request_close
	profile_bar.escape_enabled = false
	profile_bar.shop_navigation_enabled = false
	profile_bar.shop_button_action = _request_close
	add_child(profile_bar)
	_update_preview()

func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 22, 150, 48)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _build_shop_layout() -> void:
	# The form owns the shell's wide inventory/centre column; the card detail moves to the narrower
	# right column. Particle profiles and their labels need substantially more width than the card.
	var art := VBoxContainer.new()
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shell.preview.add_child(art)
	var aspect := AspectRatioContainer.new()
	aspect.ratio = 5.0 / 7.0
	aspect.custom_minimum_size = Vector2.ZERO
	aspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.add_child(aspect)
	_preview = Detail.new()
	aspect.add_child(_preview)
	art.add_child(EditorWidgets.mini_label("Artwork is supplied by the Iconic Elements card-art pack."))
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 16)
	var form_scroll := ScrollContainer.new()
	form_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	form_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var title := EditorWidgets.title_label(str(draft.name), MenuStyle.MOD_ORANGE)
	title.add_theme_font_size_override("font_size", 22)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shell.form.add_child(title)
	_shell.form.add_child(form_scroll)
	form_scroll.add_child(form)
	var container := form
	form = VBoxContainer.new(); container.add_child(form); _sections.append(form)
	form.add_child(EditorWidgets.section_header(str(draft.name), MenuStyle.POPUP_BORDER_GOLD))
	var artwork := VBoxContainer.new()
	var crop_button := _button(artwork, "EDIT CARD CROP", _open_crop_editor)
	crop_button.tooltip_text = "Set the focal point and zoom used by square board and reward art."
	_element(form, "element", "Element")
	_stat_grid=preload("res://shared/ui/editor_stat.gd").grid();form.add_child(_stat_grid)
	if draft.kind in ["creature", "weapon"]:
		_number(form, "attack", "Attack")
	if draft.kind == "creature":
		_number(form, "hp", "Health")
	if draft.kind == "shield":
		_number(form, "block", "Damage blocked")
	_number(form, "cost", "Quanta cost")
	_element(form, "cost_element", "Cost element")
	if Adapter.has_cast(draft):
		_number(form, "cast_cost", "Ability cost")
		_element(form, "cast_element", "Ability element")
	form = VBoxContainer.new(); container.add_child(form); _sections.append(form)
	form.add_child(EditorWidgets.section_header("ABILITY PRESENTATION", MenuStyle.POPUP_BORDER_GOLD))
	_scope_choice(form)
	_projectile_choice(form)
	_particle_choice(form, "tracer_particle_id", "Tracer particles", "Classic tracer (default)")
	_particle_choice(form, "impact_particle_id", "Impact particles", "Automatic element impact")
	_sound_choice(form)
	container.add_child(artwork); _sections.append(artwork)
	var help := EditorWidgets.mini_label("Saved edits apply to new matches. In PVP, the host supplies the card settings.")
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(help)
	var actions := VBoxContainer.new()
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 12)
	_shell.actions.add_child(actions)
	actions.add_child(EditorWidgets.section_header("EDIT CARD", MenuStyle.POPUP_BORDER_GOLD))
	var guidance := EditorWidgets.mini_label("Tune values in the wide center panel while the card detail remains visible on the right. Open the Faction Editor to customize element orbs and Mark sigils.")
	guidance.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	actions.add_child(guidance)
	var faction := _button(actions, "FACTION EDITOR", func() -> void: faction_editor_requested.emit())
	MenuStyle.style_navigation_button(faction, MenuStyle.MOD_ORANGE)
	var particles := _button(actions, "PARTICLE EDITOR", func() -> void: particle_editor_requested.emit())
	MenuStyle.style_dev_tool_button(particles)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	_build_bottom_bar_content(actions)

func _number(form: Node, key: String, title: String) -> void:
	var cell: Dictionary=preload("res://shared/ui/editor_stat.gd").create(title,Color.WHITE,Customization.RANGES[key][0],Customization.RANGES[key][1],int(draft[key]))
	var field: SpinBox=cell.spin
	field.value_changed.connect(func(value: float) -> void:
		draft[key] = int(value)
		if key == "block":
			draft.hp = int(value)
		_update_preview())
	_fields[key] = field
	_stat_grid.add_child(cell.container)

func _element(form: Node, key: String, title: String) -> void:
	var field := preload("res://shared/ui/editor_asset_choice.gd").new()
	field.custom_minimum_size.y = 62
	field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for index in 13:
		field.add_icon_item(Adapter.pip_texture(index), catalog.ELEMENTS[index], index)
		field.set_item_text_color(index, Adapter.element_text_color(index))
	field.select(int(draft[key]))
	field.item_selected.connect(func(index: int) -> void:
		draft[key] = index
		_update_preview()
		_refresh_particle_profiles())
	_fields[key] = field
	var row := _large_labeled_row(title, field)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(row)

func _add_choice(field: OptionButton, label: String, id: String) -> void:
	field.add_item(label)
	field.set_item_metadata(field.item_count - 1, id)

func _select_choice(field: OptionButton, id: String) -> void:
	for index: int in range(field.item_count):
		if str(field.get_item_metadata(index)) == id:
			field.select(index)
			return
	if not id.is_empty():
		_add_choice(field, "Missing · " + id, id)
		field.select(field.item_count - 1)
	else:
		field.select(0)

func _choice_id(field: OptionButton) -> String:
	return str(field.get_item_metadata(field.selected)) if field.selected >= 0 else ""

func _particle_choice(form: Node, key: String, title: String, automatic_label: String) -> void:
	var field = ParticleProfile.new()
	field.tooltip_text = "Open the live particle-profile grid."
	field.pressed.connect(_open_particle_picker.bind(key, automatic_label))
	_fields[key] = field
	_update_particle_profile(key, automatic_label)
	field.tooltip_text = "Choose a reusable particle preset; automatic values follow this card's element."
	form.add_child(EditorRow.create(title, preload("res://shared/ui/editor_particle_preview.gd").wrap(field,func() -> Dictionary:
		return {"id":field.preset_id,"label":field.display_name,"preset":field.preset})))

func _automatic_particle_id(key: String) -> StringName:
	var element := int(draft.get("element", 0))
	return ParticleDefaults.event_tracer(element, draft, {"type":"attack_target" if _presentation_scope == "__attack__" or (_presentation_scope.is_empty() and str(draft.get("kind", "")) != "spell") else "ability_target"}) if key == "tracer_particle_id" \
		else ParticleDefaults.impact_for(element)

func _automatic_particle_label(key: String, fallback: String) -> String:
	var id := _automatic_particle_id(key)
	var source: Resource = ParticleLibrary.load_by_id(str(id), &"iconic_elements")
	return "Automatic · " + str(source.display_name) if source != null else fallback

func _update_particle_profile(key: String, automatic_label: String = "Automatic") -> void:
	if not _fields.has(key):
		return
	var field = _fields[key]
	var authored := StringName(_presentation_value(key))
	var resolved := _automatic_particle_id(key) if authored == &"" else authored
	if key == "tracer_particle_id":
		resolved = Presentation.tracer({"tracer_particle_id": str(authored), "projectile_style": _presentation_value("projectile_style")}, resolved)
	var source: Resource = null if resolved == &"__none__" else ParticleLibrary.load_by_id(
		str(resolved), &"iconic_elements")
	var label := "None" if authored == &"__none__" else _automatic_particle_label(key, automatic_label) \
		if authored == &"" else str(source.display_name) if source != null else "Missing · " + str(authored)
	if key == "tracer_particle_id" and not _presentation_value("projectile_style").is_empty():
		label = "None" if resolved == &"__none__" else str(source.display_name) if source != null else "Missing · " + str(resolved)
	if source != null and source.inherit_element_color:
		source = source.duplicate(true)
		source.base_color = Adapter.element_text_color(int(draft.get("element", 0)))
		source.palette_colors = PackedColorArray([source.base_color])
	if source!=null and key=="tracer_particle_id":
		source=source.duplicate(true)
		preload("res://shared/vfx/beam_parameters.gd").apply(source,_beam_values())
	field.configure(authored, label, source, true)

func _refresh_particle_profiles() -> void:
	_update_particle_profile("tracer_particle_id", "Automatic quanta beam")
	_update_particle_profile("impact_particle_id", "Automatic element impact")

func _open_particle_picker(key: String, automatic_label: String) -> void:
	if is_instance_valid(_particle_popup):
		return
	var picker = ParticlePicker.new()
	picker.configure(&"iconic_elements", StringName(_presentation_value(key)),
		_automatic_particle_id(key), _automatic_particle_label(key, automatic_label))
	picker.preset_selected.connect(func(id: StringName) -> void:
		_set_presentation_value(key, str(id))
		_update_particle_profile(key, automatic_label)
		if is_instance_valid(_particle_popup):
			_particle_popup.queue_free()
		_particle_popup = null)
	_particle_popup = ModPopup.open_content(self, "CHOOSE " + key.trim_suffix("_particle_id").replace("_", " ").to_upper(),
		picker, Vector2(1180, 760))
	_particle_popup.z_index = 130
	_particle_popup.tree_exited.connect(func() -> void: _particle_popup = null)

func _sound_choice(form: Node) -> void:
	var key := "sound_effect_id"
	var field := preload("res://shared/ui/editor_asset_choice.gd").new()
	field.custom_minimum_size.y = 62
	_add_choice(field, "Automatic element sound", "")
	_add_choice(field, "None", "__none__")
	if SemanticAV.private_enabled():
		for id: String in SemanticAV.HASHES.SHA256:
			_add_choice(field, SemanticAV.clip_title(id), "elements_private/" + id)
	for id: StringName in AudioMgr.sound_ids():
		if not SemanticAV.private_enabled() or str(id).begins_with("cc0_"):
			_add_choice(field, String(id).capitalize(), String(id))
	_select_choice(field, _presentation_value(key))
	field.item_selected.connect(func(_index: int) -> void:
		var id := _choice_id(field)
		_set_presentation_value(key, id)
)
	_fields[key] = field
	form.add_child(_large_labeled_row("Impact sound", preload("res://shared/ui/audio_clip_preview.gd").wrap(field)))

func _build_bottom_bar_content(bar: BoxContainer) -> void:
	_button(bar, "RESET CARD", _reset)
	_button(bar, "MOD OVERLAY", _open_mod_overlay)
	_status = EditorWidgets.status_label()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar.add_child(_status)
	MenuStyle.style_start_button(_button(bar, "SAVE TO MOD", _save))


func _large_labeled_row(title: String, field: Control) -> BoxContainer:
	return EditorRow.create(title, field)

func _update_preview() -> void:
	if _preview != null:
		_preview.update_presentation(Adapter.presentation(draft))

func _choose_art() -> void:
	if str(draft.kind) == "pillar":
		return
	var picker := ArtPicker.new()
	picker.configure_upload(ProfileMgr.get_profile_path("mods/iconic_elements/art"), card_id,
		str(draft.get("art_path", "")))
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# ArtPicker owns the scrolling grid so its filter row stays pinned at the popup top.
	_art_picker = ModPopup.open_content(self, "CHOOSE CARD ART", picker, Vector2(1200, 650))
	_art_picker.z_index = 130
	picker.entry_selected.connect(func(entry: AssetEntry) -> void:
		draft.art_file = entry.path.get_file()
		draft.art_path = entry.path
		_update_preview()
		_art_picker.queue_free()
		_art_picker = null)
	picker.image_selected.connect(func(path: String) -> void:
		# CARD entries have no path and are handled by entry_selected. A non-empty path here is the
		# freshly imported profile-local image emitted by the shared upload workflow. Defer it because
		# clicking an existing uploaded thumbnail emits entry_selected immediately afterward.
		if not path.is_empty():
			_apply_uploaded_art.call_deferred(path))

func _apply_uploaded_art(path: String) -> void:
	if not is_instance_valid(_art_picker):
		return
	draft.art_file = path.get_file()
	draft.art_path = path
	_update_preview()
	_art_picker.queue_free()
	_art_picker = null

func changes() -> Dictionary:
	var result: Dictionary = {}
	for key: String in _fields:
		if key == "beam_controls": continue
		if Customization.RANGES.has(key):
			result[key] = int(draft[key])
		else:
			var value := str(draft.get(key, ""))
			if not value.is_empty():
				result[key] = value
	if draft.has("beam_parameters"): result.beam_parameters = draft.beam_parameters.duplicate(true)
	if not draft.get("ability_presentation", {}).is_empty():
		result["ability_presentation"] = draft.ability_presentation.duplicate(true)
	if draft.get("art_focus", {}) is Dictionary and not draft.get("art_focus", {}).is_empty():
		result["art_focus"] = draft.art_focus.duplicate(true)
	return result

func _open_crop_editor() -> void:
	if is_instance_valid(_crop_popup):
		return
	_crop_texture = Adapter.detail_art(draft)
	if _crop_texture == null:
		EditorWidgets.set_status(_status, "This card has no artwork to crop.", false)
		return
	_crop_focus = Adapter.card_focus(draft)
	if _crop_focus == null:
		_crop_focus = ArtFocus.new()
	else:
		_crop_focus = ArtFocus.copy_of(_crop_focus)
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(820, 650)
	content.add_theme_constant_override("separation", 12)
	var hint := EditorWidgets.mini_label("Drag the focal point over the artwork. The square shows what board and slot rewards will keep.")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(hint)
	var frame := AspectRatioContainer.new()
	frame.ratio = float(_crop_texture.get_width()) / maxf(1.0, float(_crop_texture.get_height()))
	frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(frame)
	var art := TextureRect.new()
	art.texture = _crop_texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	frame.add_child(art)
	_crop_overlay = FocusFramingOverlay.new()
	_crop_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_crop_overlay.focus_changed.connect(func(point: Vector2) -> void: _crop_focus.focal_point = point)
	_crop_overlay.zoom_changed.connect(func(value: float) -> void: _crop_slider.value = value)
	art.add_child(_crop_overlay)
	var source_size := Vector2(_crop_texture.get_width(), _crop_texture.get_height())
	_crop_overlay.set_framing(source_size, _crop_focus.focal_point, _crop_focus.zoom)
	var zoom_row := HBoxContainer.new()
	zoom_row.add_theme_constant_override("separation", 10)
	content.add_child(zoom_row)
	zoom_row.add_child(EditorWidgets.mini_label("Zoom"))
	_crop_slider = HSlider.new()
	_crop_slider.min_value = 1.0
	_crop_slider.max_value = 3.0
	_crop_slider.step = 0.05
	_crop_slider.value = _crop_focus.zoom
	_crop_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crop_slider.value_changed.connect(func(value: float) -> void:
		_crop_focus.zoom = value
		_crop_overlay.set_framing(source_size, _crop_focus.focal_point, value))
	zoom_row.add_child(_crop_slider)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	_button(actions, "RESET", func() -> void:
		_crop_focus = ArtFocus.new()
		_crop_slider.value = 1.0
		_crop_overlay.set_framing(source_size, _crop_focus.focal_point, 1.0))
	_button(actions, "APPLY", _apply_crop)
	_crop_popup = ModPopup.open_content(self, "CARD CROP FOCUS", content, Vector2(1000, 760))
	_crop_popup.z_index = 130

func _apply_crop() -> void:
	if _crop_focus == null:
		return
	if ArtFocus.is_identity(_crop_focus):
		draft.erase("art_focus")
	else:
		draft["art_focus"] = {"focal_point": [_crop_focus.focal_point.x, _crop_focus.focal_point.y],
			"zoom": _crop_focus.zoom}
	_update_preview()
	if is_instance_valid(_crop_popup):
		_crop_popup.queue_free()
	_crop_popup = null

func _save() -> void:
	_commit(changes(), "Card saved for new matches.")

func _reset() -> void:
	_commit({}, "Profile card edits cleared.")

func _commit(value: Dictionary, message: String) -> void:
	var result: Error = catalog.save_card(card_id, value)
	if result != OK:
		EditorWidgets.set_status(_status, "Could not save card: " + error_string(result), false)
		return
	preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").apply(catalog)
	_refresh_saved_card(message)

func _refresh_saved_card(message: String) -> void:
	draft = catalog.cards[card_id].duplicate(true)
	_initial = draft.duplicate(true)
	_presentation_scope = ""
	if is_instance_valid(_scope_picker): _scope_picker.select(0)
	for key: String in _fields:
		if key == "beam_controls":
			_fields[key].load_values(_beam_values())
			continue
		if _fields[key] is SpinBox:
			_fields[key].set_value_no_signal(int(draft[key]))
		elif key in ["tracer_particle_id", "impact_particle_id"]:
			_update_particle_profile(key)
		elif key in Customization.PRESENTATION_KEYS:
			_select_choice(_fields[key], str(draft.get(key, "")))
		else:
			_fields[key].select(int(draft[key]))
	_update_preview()
	EditorWidgets.set_status(_status, message)
	saved.emit()

func _open_mod_overlay() -> void:
	if draft != _initial:
		EditorWidgets.set_status(_status, "Save the current card before opening Mod Overlay.", false)
		return
	var panel := preload("res://mods/iconic_elements/scripts/customization_overlay_panel.gd").new()
	panel.name = "CustomizationOverlayPanel"
	panel.configure(catalog)
	panel.imported.connect(func() -> void: _refresh_saved_card("Overlay imported for new matches."))
	ModPopup.open_content(self, "MOD OVERLAY", panel, Vector2(900, 650))

func _request_close() -> void:
	if draft == _initial:
		closed.emit()
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("UNSAVED CARD", "Discard the unsaved card changes?", "DISCARD", "KEEP EDITING")
	dialog.z_index = 150
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		closed.emit())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not is_instance_valid(_art_picker):
		get_viewport().set_input_as_handled()
		_request_close()

func _presentation_value(key: String) -> String:
	if _presentation_scope.is_empty(): return str(draft.get(key, ""))
	return str(draft.get("ability_presentation", {}).get(_presentation_scope, {}).get(key, ""))

func _set_presentation_value(key: String, value: String) -> void:
	if _presentation_scope.is_empty(): draft[key] = value; return
	if not draft.has("ability_presentation"): draft["ability_presentation"] = {}
	if not draft.ability_presentation.has(_presentation_scope): draft.ability_presentation[_presentation_scope] = {}
	if value.is_empty(): draft.ability_presentation[_presentation_scope].erase(key)
	else: draft.ability_presentation[_presentation_scope][key] = value
	if draft.ability_presentation[_presentation_scope].is_empty(): draft.ability_presentation.erase(_presentation_scope)

func _scope_choice(form: Node) -> void:
	var scope := preload("res://shared/ui/editor_asset_choice.gd").new()
	scope.name = "AbilityPresentationScope"
	_scope_picker = scope
	_add_choice(scope, "All abilities / card defaults", "")
	for key: String in Presentation.keys_for(draft):
		_add_choice(scope, "Normal attack" if key == "__attack__" else key.capitalize(), key)
	scope.item_selected.connect(func(_index: int) -> void:
		_presentation_scope = _choice_id(scope)
		if _fields.has("beam_controls"):_fields.beam_controls.load_values(_beam_values())
		_refresh_particle_profiles()
		for key: String in ["sound_effect_id", "projectile_style"]:
			_select_choice(_fields[key], _presentation_value(key)))
	form.add_child(_large_labeled_row("Apply to", scope))

func _projectile_choice(form: Node) -> void:
	_fields.beam_controls=preload("res://shared/ui/beam_parameter_editor.gd").new()
	_fields.beam_controls.load_values(_beam_values())
	form.add_child(_fields.beam_controls)
	_fields.beam_controls.parameters_changed.connect(func(values:Dictionary):
		if _presentation_scope.is_empty():draft.beam_parameters=values
		else:
			if not draft.has("ability_presentation"):draft.ability_presentation={}
			if not draft.ability_presentation.has(_presentation_scope):draft.ability_presentation[_presentation_scope]={}
			draft.ability_presentation[_presentation_scope].beam_parameters=values
		_refresh_particle_profiles())
	var field := preload("res://shared/ui/editor_asset_choice.gd").new()
	field.custom_minimum_size.y = 62
	for id: String in Presentation.STYLES:
		_add_choice(field, "Automatic / selected particle" if id.is_empty() else "None" if id == "__none__" else id.replace("_", " ").capitalize(), id)
	_select_choice(field, _presentation_value("projectile_style"))
	field.item_selected.connect(func(_index: int) -> void:
		_set_presentation_value("projectile_style", _choice_id(field))
		_refresh_particle_profiles())
	_fields.projectile_style = field
	form.add_child(_large_labeled_row("Projectile family", field))

func _show_section(index: int) -> void:
	_shell.sections.select(index)
	for i in _sections.size(): _sections[i].visible = i == index

func _beam_values() -> Dictionary:
	return draft.get("ability_presentation",{}).get(_presentation_scope,{}).get("beam_parameters",draft.get("beam_parameters",{}))
