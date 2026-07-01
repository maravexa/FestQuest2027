## CutsceneEditor — the 2D cutscene authoring tool (dev tool, drop-in overlay).
##
## Mirrors the Theme / Card editors: a framed full-screen overlay (process_mode ALWAYS, Esc closes)
## that edits an in-memory working copy of a CutsceneDefinition and commits it with "Save to Core"
## (ResourceSaver, via CutsceneLibrary) into res://shared/data/cutscenes/<id>.tres. A dropdown loads
## any existing cutscene; "New" starts a blank one.
##
## Layout: left = the beat list + add/move/delete; middle = scrollable settings (cutscene-wide
## playback / transition / advance-mode toggle, then the selected beat's background + dialogue);
## right = a live SubViewport preview of the selected beat plus a "Play Full Preview" button that
## runs the real CutscenePlayer over the editor.
##
## Open it with CutsceneEditor.open_for(host). Emits `closed` when dismissed.
##
## Field callbacks are routed through the small named helpers _apply() / _set_and_rebuild() so every
## connected lambda stays a single-line inline call (the house style; see card_editor_controller.gd).
class_name CutsceneEditor
extends Control

signal closed

const _TRANSITION_ITEMS: PackedStringArray = ["None", "Fade", "Wipe", "Dissolve", "Pixelate"]

var _working: CutsceneDefinition = null
var _sel_index: int = -1
var _preview_player: CutscenePlayer = null

# Chrome.
var _cutscene_dropdown: OptionButton
var _beat_list: ItemList
var _fields: VBoxContainer
var _status_label: Label

# Live preview (SubViewport rendered at design resolution, shown scaled-to-fit).
var _pv_texture: TextureRect
var _pv_viewport: SubViewport
var _pv_bg: TextureRect
var _pv_dialogue: DialogueBox

# Active FileDialog (kept so it isn't GC'd mid-pick) and its pending callback. Still used for the
# audio + 3D-model path fields; the 2D image fields now use the in-game asset loader below instead.
var _file_dialog: FileDialog = null
var _file_callback: Callable = Callable()

# Active in-game asset-loader modal (the AssetPickerGrid that replaces the OS file dialog for the
# background + 2D portrait image) and the pending callback fed the chosen image's res:// path.
var _image_picker_overlay: Control = null
var _image_pick_callback: Callable = Callable()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_reload_cutscene_dropdown()
	var entries: Array[Dictionary] = CutsceneLibrary.list_cutscenes()
	if entries.is_empty():
		_new_cutscene()
	else:
		_load_cutscene(StringName(entries[0]["id"]))


## Convenience: instantiate the editor into `host`'s viewport so it overlays the same screen.
static func open_for(host: Node) -> CutsceneEditor:
	var editor: CutsceneEditor = (load("res://shared/ui/cutscene/cutscene_editor.tscn") as PackedScene).instantiate() as CutsceneEditor
	host.get_viewport().add_child(editor)
	return editor


# ──────────────────────────────────────────────────────────────────────────
# UI construction (chrome mirrors theme_editor.gd)
# ──────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40
	frame.offset_top = 40
	frame.offset_right = -40
	frame.offset_bottom = -40
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.06, 0.06, 0.08, 0.98)
	frame_style.border_color = Color(0.8, 0.6, 0.0, 0.85)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(10)
	frame_style.content_margin_left = 18
	frame_style.content_margin_right = 18
	frame_style.content_margin_top = 14
	frame_style.content_margin_bottom = 14
	frame.add_theme_stylebox_override("panel", frame_style)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	_build_top_bar(col)
	col.add_child(HSeparator.new())
	_build_body(col)
	col.add_child(HSeparator.new())
	_build_bottom_bar(col)


func _build_top_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var title := Label.new()
	title.text = "CUTSCENE EDITOR"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	bar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var ctx_label := Label.new()
	ctx_label.text = "Cutscene:"
	ctx_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	bar.add_child(ctx_label)

	_cutscene_dropdown = ThemedDropdown.new()
	_cutscene_dropdown.custom_minimum_size = Vector2(240, 0)
	_cutscene_dropdown.item_selected.connect(_on_cutscene_selected)
	bar.add_child(_cutscene_dropdown)

	var new_btn := Button.new()
	new_btn.text = "New"
	MenuStyle.style_menu_button(new_btn, 16, 90, 36)
	new_btn.pressed.connect(_new_cutscene)
	bar.add_child(new_btn)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_menu_button(close_btn, 16, 130, 36)
	close_btn.pressed.connect(_on_close_pressed)
	bar.add_child(close_btn)


func _build_body(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)

	_build_beat_list_column(body)
	_build_fields_column(body)
	_build_preview_column(body)


func _build_beat_list_column(parent: HBoxContainer) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.custom_minimum_size = Vector2(220, 0)
	parent.add_child(col)

	var header := Label.new()
	header.text = "BEATS"
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	col.add_child(header)

	_beat_list = ItemList.new()
	_beat_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_beat_list.item_selected.connect(_on_beat_selected)
	col.add_child(_beat_list)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 4)
	col.add_child(row1)
	_make_small_button(row1, "+ Add", _on_add_beat)
	_make_small_button(row1, "Duplicate", _on_duplicate_beat)
	_make_small_button(row1, "Delete", _on_delete_beat)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 4)
	col.add_child(row2)
	_make_small_button(row2, "▲ Up", _on_move_beat_up)
	_make_small_button(row2, "▼ Down", _on_move_beat_down)


func _build_fields_column(parent: HBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.4
	parent.add_child(scroll)

	_fields = VBoxContainer.new()
	_fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields.add_theme_constant_override("separation", 6)
	scroll.add_child(_fields)


func _build_preview_column(parent: HBoxContainer) -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	parent.add_child(col)

	var header := HBoxContainer.new()
	col.add_child(header)
	var pv_title := Label.new()
	pv_title.text = "PREVIEW (selected beat)"
	pv_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	header.add_child(pv_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	var play_btn := Button.new()
	play_btn.text = "▶ Play Full Preview"
	MenuStyle.style_menu_button(play_btn, 14, 180, 32)
	play_btn.pressed.connect(_on_play_preview)
	header.add_child(play_btn)

	var pv_frame := PanelContainer.new()
	pv_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv_frame.clip_contents = true
	var fs := StyleBoxFlat.new()
	fs.bg_color = Color(0.02, 0.02, 0.03, 1.0)
	fs.border_color = Color(0.3, 0.3, 0.35, 0.8)
	fs.set_border_width_all(1)
	fs.set_corner_radius_all(6)
	pv_frame.add_theme_stylebox_override("panel", fs)
	col.add_child(pv_frame)

	_pv_texture = TextureRect.new()
	_pv_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pv_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pv_texture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pv_texture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pv_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv_frame.add_child(_pv_texture)

	_pv_viewport = SubViewport.new()
	_pv_viewport.size = Vector2i(1280, 720)
	_pv_viewport.transparent_bg = false
	_pv_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_pv_texture.add_child(_pv_viewport)
	_pv_texture.texture = _pv_viewport.get_texture()

	var pv_backdrop := ColorRect.new()
	pv_backdrop.color = Color(0.03, 0.03, 0.05, 1.0)
	pv_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pv_viewport.add_child(pv_backdrop)

	_pv_bg = TextureRect.new()
	_pv_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pv_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_pv_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pv_viewport.add_child(_pv_bg)

	_pv_dialogue = DialogueBox.new()
	_pv_dialogue.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_pv_dialogue.offset_top = -240.0
	_pv_dialogue.offset_left = 60.0
	_pv_dialogue.offset_right = -60.0
	_pv_dialogue.offset_bottom = -40.0
	_pv_viewport.add_child(_pv_dialogue)


func _build_bottom_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var save_btn := Button.new()
	save_btn.text = "Save to Core"
	MenuStyle.style_menu_button(save_btn, 16, 150, 40)
	MenuStyle.style_save_to_core_button(save_btn)
	save_btn.pressed.connect(_on_save_pressed)
	bar.add_child(save_btn)

	var delete_btn := Button.new()
	delete_btn.text = "Delete Cutscene"
	MenuStyle.style_menu_button(delete_btn, 16, 160, 40)
	MenuStyle.style_back_button(delete_btn)
	delete_btn.pressed.connect(_on_delete_cutscene)
	bar.add_child(delete_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	bar.add_child(_status_label)


# ──────────────────────────────────────────────────────────────────────────
# Cutscene load / new / save / delete
# ──────────────────────────────────────────────────────────────────────────

func _reload_cutscene_dropdown() -> void:
	_cutscene_dropdown.clear()
	for e: Dictionary in CutsceneLibrary.list_cutscenes():
		_cutscene_dropdown.add_item(String(e["title"]))
		_cutscene_dropdown.set_item_metadata(_cutscene_dropdown.item_count - 1, e["id"])


func _select_dropdown_for(cutscene_id: StringName) -> void:
	for i: int in _cutscene_dropdown.item_count:
		if StringName(_cutscene_dropdown.get_item_metadata(i)) == cutscene_id:
			_cutscene_dropdown.select(i)
			return


func _on_cutscene_selected(index: int) -> void:
	_load_cutscene(StringName(_cutscene_dropdown.get_item_metadata(index)))


func _load_cutscene(cutscene_id: StringName) -> void:
	var loaded: CutsceneDefinition = CutsceneLibrary.load_cutscene(cutscene_id)
	if loaded == null:
		_set_status("Could not load cutscene '%s'." % cutscene_id, true)
		_new_cutscene()
		return
	# Edit a deep copy so changes aren't committed until Save to Core.
	_working = loaded.duplicate(true) as CutsceneDefinition
	_sel_index = 0 if _working.beat_count() > 0 else -1
	_select_dropdown_for(cutscene_id)
	_refresh_all()
	_set_status("Editing: %s" % _working.title, false)


func _new_cutscene() -> void:
	_working = CutsceneDefinition.new()
	_working.cutscene_id = _unique_id()
	_working.title = "New Cutscene"
	var line := DialogueLine.new()
	line.speaker_name = "Narrator"
	line.text = "Once upon a time…"
	var beat := CutsceneBeat.new()
	beat.dialogue = line
	var beats: Array[CutsceneBeat] = []
	beats.append(beat)
	_working.beats = beats
	_sel_index = 0
	_refresh_all()
	_set_status("New cutscene (unsaved).", false)


## A cutscene id not already used by a saved cutscene.
func _unique_id() -> StringName:
	var used: Dictionary = {}
	for e: Dictionary in CutsceneLibrary.list_cutscenes():
		used[StringName(e["id"])] = true
	var n: int = 1
	while used.has(StringName("cutscene_%d" % n)):
		n += 1
	return StringName("cutscene_%d" % n)


func _on_save_pressed() -> void:
	if _working == null:
		return
	if _working.cutscene_id == &"":
		_working.cutscene_id = StringName(_slugify(_working.title)) if _working.title != "" else _unique_id()
	var err: int = CutsceneLibrary.save_cutscene(_working)
	if err == OK:
		_set_status("Saved to core → %s" % CutsceneLibrary.path_for(_working.cutscene_id), false)
		_reload_cutscene_dropdown()
		_select_dropdown_for(_working.cutscene_id)
	else:
		_set_status("Save failed (err %d). Project files may be read-only." % err, true)


func _on_delete_cutscene() -> void:
	if _working == null or _working.cutscene_id == &"":
		return
	var err: int = CutsceneLibrary.delete_cutscene(_working.cutscene_id)
	if err == OK:
		_set_status("Deleted %s." % _working.cutscene_id, false)
		_reload_cutscene_dropdown()
		var entries: Array[Dictionary] = CutsceneLibrary.list_cutscenes()
		if entries.is_empty():
			_new_cutscene()
		else:
			_load_cutscene(StringName(entries[0]["id"]))
	else:
		_set_status("Delete failed (err %d)." % err, true)


# ──────────────────────────────────────────────────────────────────────────
# Beat list operations
# ──────────────────────────────────────────────────────────────────────────

func _sel_beat() -> CutsceneBeat:
	if _working == null or _sel_index < 0 or _sel_index >= _working.beat_count():
		return null
	return _working.beats[_sel_index]


func _on_beat_selected(index: int) -> void:
	_sel_index = index
	_rebuild_fields()
	_refresh_preview()


func _on_add_beat() -> void:
	if _working == null:
		return
	_working.beats.append(CutsceneBeat.new())
	_sel_index = _working.beat_count() - 1
	_refresh_all()


func _on_duplicate_beat() -> void:
	var beat: CutsceneBeat = _sel_beat()
	if beat == null:
		return
	_working.beats.insert(_sel_index + 1, beat.duplicate(true) as CutsceneBeat)
	_sel_index += 1
	_refresh_all()


func _on_delete_beat() -> void:
	if _sel_beat() == null:
		return
	_working.beats.remove_at(_sel_index)
	_sel_index = mini(_sel_index, _working.beat_count() - 1)
	_refresh_all()


func _on_move_beat_up() -> void:
	if _sel_index <= 0:
		return
	var b: CutsceneBeat = _working.beats[_sel_index]
	_working.beats.remove_at(_sel_index)
	_working.beats.insert(_sel_index - 1, b)
	_sel_index -= 1
	_refresh_all()


func _on_move_beat_down() -> void:
	if _sel_index < 0 or _sel_index >= _working.beat_count() - 1:
		return
	var b: CutsceneBeat = _working.beats[_sel_index]
	_working.beats.remove_at(_sel_index)
	_working.beats.insert(_sel_index + 1, b)
	_sel_index += 1
	_refresh_all()


func _refresh_beat_list() -> void:
	_beat_list.clear()
	if _working == null:
		return
	for i: int in _working.beat_count():
		_beat_list.add_item(_beat_label(i))
	if _sel_index >= 0 and _sel_index < _beat_list.item_count:
		_beat_list.select(_sel_index)


func _beat_label(i: int) -> String:
	var beat: CutsceneBeat = _working.beats[i]
	var bits: PackedStringArray = []
	if beat.background != null:
		bits.append("🖼")
	if beat.dialogue != null and beat.dialogue.speaker_name != "":
		bits.append(beat.dialogue.speaker_name)
	elif beat.dialogue != null and beat.dialogue.text != "":
		bits.append(beat.dialogue.text.substr(0, 18))
	var tag: String = (" — " + " ".join(bits)) if bits.size() > 0 else ""
	return "%d.%s" % [i + 1, tag]


# ──────────────────────────────────────────────────────────────────────────
# Refresh orchestration
# ──────────────────────────────────────────────────────────────────────────

func _refresh_all() -> void:
	_refresh_beat_list()
	_rebuild_fields()
	_refresh_preview()


## A plain field changed: repaint the preview and refresh the (cheap) beat-list labels.
func _after_field_change() -> void:
	_refresh_preview()
	_refresh_beat_list()


## Setter wiring used by the field builders so every connected lambda stays a single-line inline call.
func _apply(setter: Callable, v: Variant) -> void:
	setter.call(v)
	_after_field_change()


## Like _apply, but also rebuilds the field list — for toggles that change which fields are shown.
func _set_and_rebuild(setter: Callable, v: Variant) -> void:
	setter.call(v)
	_rebuild_fields()
	_after_field_change()


# ──────────────────────────────────────────────────────────────────────────
# Field list (cutscene settings + selected beat)
# ──────────────────────────────────────────────────────────────────────────

func _rebuild_fields() -> void:
	for child: Node in _fields.get_children():
		child.queue_free()
	if _working == null:
		return
	_build_cutscene_fields()
	_build_beat_fields()


func _build_cutscene_fields() -> void:
	_add_section("Cutscene")
	_add_line_edit("Title", _working.title, func(t: String) -> void: _working.title = t)
	_add_line_edit("ID (file name)", String(_working.cutscene_id), func(t: String) -> void: _working.cutscene_id = StringName(t))
	_add_option("Type", ["2D", "3D (stub)"], int(_working.cutscene_type), func(v: int) -> void: _working.cutscene_type = v as CutsceneDefinition.CutsceneType)

	_add_section("Playback")
	_add_option_rebuild("Advance Mode", ["Manual (Next)", "Timer (auto)"], int(_working.advance_mode), func(v: int) -> void: _working.advance_mode = v)
	if _working.advance_mode == CutsceneDefinition.AdvanceMode.TIMER:
		_add_float("Default Beat Seconds", _working.default_beat_seconds, 0.5, 30.0, 0.5, func(v: float) -> void: _working.default_beat_seconds = v)
	_add_check("Allow Skip", _working.allow_skip, func(v: bool) -> void: _working.allow_skip = v)

	_add_section("Transitions")
	_add_option("Intro", _TRANSITION_ITEMS, _working.intro_transition, func(v: int) -> void: _working.intro_transition = v)
	_add_option("Outro", _TRANSITION_ITEMS, _working.outro_transition, func(v: int) -> void: _working.outro_transition = v)
	_add_float("Transition Seconds", _working.transition_seconds, 0.05, 5.0, 0.05, func(v: float) -> void: _working.transition_seconds = v)
	_add_color("Transition Color", _working.transition_color, func(c: Color) -> void: _working.transition_color = c)

	_add_section("Audio")
	_add_resource_path("Music", _music_path(), "*.ogg,*.wav,*.mp3 ; Audio", func(p: String) -> void: _set_music(p))


func _build_beat_fields() -> void:
	var beat: CutsceneBeat = _sel_beat()
	if beat == null:
		_add_section("Beat")
		var hint := Label.new()
		hint.text = "No beat selected. Use “+ Add” to create one."
		hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
		_fields.add_child(hint)
		return

	_add_section("Beat %d — Background" % (_sel_index + 1))
	_add_texture("Background Image", beat.background, func(tex: Texture2D) -> void: beat.background = tex)
	_add_option("Fill", ["Cover", "Contain"], int(beat.background_fill), func(v: int) -> void: beat.background_fill = v as CutsceneBeat.BackgroundFill)

	_add_section("Beat %d — Dialogue" % (_sel_index + 1))
	_add_check_rebuild("Has Dialogue", beat.dialogue != null, func(v: bool) -> void: beat.dialogue = DialogueLine.new() if v else null)

	if beat.dialogue != null:
		var line: DialogueLine = beat.dialogue
		_add_line_edit("  Speaker Name", line.speaker_name, func(t: String) -> void: line.speaker_name = t)
		_add_color("  Speaker Color", line.speaker_color, func(c: Color) -> void: line.speaker_color = c)
		_add_text_edit("  Text (BBCode)", line.text, func(t: String) -> void: line.text = t)
		_add_float("  Chars/sec (0 = instant)", line.chars_per_second, 0.0, 200.0, 1.0, func(v: float) -> void: line.chars_per_second = v)
		_add_option_rebuild("  Portrait", ["None", "2D Texture", "3D Model"], int(line.portrait_kind), func(v: int) -> void: line.portrait_kind = v)
		match line.portrait_kind:
			DialogueLine.PortraitKind.TEXTURE_2D:
				_add_texture("  Portrait Texture", line.portrait_texture, func(tex: Texture2D) -> void: line.portrait_texture = tex)
			DialogueLine.PortraitKind.MODEL_3D:
				_add_resource_path("  Portrait Model", line.portrait_model_path, "*.glb,*.gltf,*.tscn ; 3D Model", func(p: String) -> void: line.portrait_model_path = p)
		if line.portrait_kind != DialogueLine.PortraitKind.NONE:
			_add_option("  Portrait Side", ["Left", "Right"], int(line.portrait_side), func(v: int) -> void: line.portrait_side = v)

	if _working.advance_mode == CutsceneDefinition.AdvanceMode.TIMER:
		_add_float("Hold Seconds (0 = default)", beat.hold_seconds, 0.0, 30.0, 0.5, func(v: float) -> void: beat.hold_seconds = v)


func _set_music(path: String) -> void:
	_working.music = (load(path) as AudioStream) if path != "" else null


# ──────────────────────────────────────────────────────────────────────────
# Live preview of the selected beat
# ──────────────────────────────────────────────────────────────────────────

func _refresh_preview() -> void:
	if _pv_dialogue == null:
		return
	var beat: CutsceneBeat = _sel_beat()
	if beat == null:
		_pv_bg.texture = null
		_pv_dialogue.clear()
		_pv_dialogue.visible = false
		return
	_pv_bg.texture = beat.background
	_pv_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if beat.background_fill == CutsceneBeat.BackgroundFill.COVER else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if beat.dialogue != null and not beat.dialogue.is_empty():
		_pv_dialogue.visible = true
		_pv_dialogue.show_line(beat.dialogue)
		_pv_dialogue.skip_reveal()  # static preview shows the whole line
	else:
		_pv_dialogue.clear()
		_pv_dialogue.visible = false


func _on_play_preview() -> void:
	if _working == null or _preview_player != null:
		return
	# Play a deep copy so the live editor state is frozen for the duration of the preview.
	var snapshot: CutsceneDefinition = _working.duplicate(true) as CutsceneDefinition
	_preview_player = CutscenePlayer.play_for(self, snapshot, true)
	_preview_player.finished.connect(_on_preview_finished)


func _on_preview_finished() -> void:
	_preview_player = null


# ──────────────────────────────────────────────────────────────────────────
# Field builders — each connects a single-line inline lambda into _apply/_set_and_rebuild
# ──────────────────────────────────────────────────────────────────────────

func _add_section(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title.to_upper()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	_fields.add_child(lbl)


func _make_field_row(label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(180, 0)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	row.add_child(lbl)
	_fields.add_child(row)
	return row


func _add_line_edit(label_text: String, value: String, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var edit := LineEdit.new()
	edit.text = value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(func(t: String) -> void: _apply(setter, t))
	row.add_child(edit)


func _add_text_edit(label_text: String, value: String, setter: Callable) -> void:
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	_fields.add_child(lbl)
	var edit := TextEdit.new()
	edit.text = value
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size = Vector2(0, 90)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_changed.connect(func() -> void: _apply(setter, edit.text))
	_fields.add_child(edit)


func _build_option_control(label_text: String, items: PackedStringArray, selected: int) -> OptionButton:
	var row := _make_field_row(label_text)
	var opt := ThemedDropdown.new()
	for item: String in items:
		opt.add_item(item)
	if selected >= 0 and selected < opt.item_count:
		opt.select(selected)
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(opt)
	return opt


## Plain dropdown: the chosen index is pushed through the setter (then the preview repaints).
func _add_option(label_text: String, items: PackedStringArray, selected: int, setter: Callable) -> void:
	_build_option_control(label_text, items, selected).item_selected.connect(func(v: int) -> void: _apply(setter, v))


## Dropdown that also rebuilds the field list — for toggles that change which fields are shown.
func _add_option_rebuild(label_text: String, items: PackedStringArray, selected: int, setter: Callable) -> void:
	_build_option_control(label_text, items, selected).item_selected.connect(func(v: int) -> void: _set_and_rebuild(setter, v))


func _build_check_control(label_text: String, value: bool) -> CheckButton:
	var row := _make_field_row(label_text)
	var check := CheckButton.new()
	check.button_pressed = value
	row.add_child(check)
	return check


func _add_check(label_text: String, value: bool, setter: Callable) -> void:
	_build_check_control(label_text, value).toggled.connect(func(v: bool) -> void: _apply(setter, v))


func _add_check_rebuild(label_text: String, value: bool, setter: Callable) -> void:
	_build_check_control(label_text, value).toggled.connect(func(v: bool) -> void: _set_and_rebuild(setter, v))


func _add_float(label_text: String, value: float, min_v: float, max_v: float, step: float, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(120, 0)
	spin.value_changed.connect(func(v: float) -> void: _apply(setter, v))
	row.add_child(spin)


func _add_color(label_text: String, value: Color, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(140, 28)
	picker.color = value
	picker.edit_alpha = true
	picker.color_changed.connect(func(c: Color) -> void: _apply(setter, c))
	row.add_child(picker)


## A 2D-image field (the beat background + the 2D portrait): a small thumbnail, a Browse and a Clear
## button. Browse opens the in-game ASSET LOADER (a thumbnail selection grid of the project's images) —
## the same picker the profile-picture grid and the card / faction editors use — NOT the OS file dialog.
func _add_texture(label_text: String, value: Texture2D, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(96, 54)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = value
	row.add_child(thumb)
	var browse := Button.new()
	browse.text = "Browse"
	browse.pressed.connect(func() -> void: _pick_texture(setter, thumb))
	row.add_child(browse)
	var clear := Button.new()
	clear.text = "✕"
	clear.pressed.connect(func() -> void: _clear_texture(setter, thumb))
	row.add_child(clear)


func _pick_texture(setter: Callable, thumb: TextureRect) -> void:
	_open_image_picker("Pick a 2D Image", func(path: String) -> void: _on_texture_picked(path, setter, thumb))


func _on_texture_picked(path: String, setter: Callable, thumb: TextureRect) -> void:
	var tex: Texture2D = load(path) as Texture2D
	setter.call(tex)
	thumb.texture = tex
	_after_field_change()


func _clear_texture(setter: Callable, thumb: TextureRect) -> void:
	setter.call(null)
	thumb.texture = null
	_after_field_change()


## A res:// path field (audio / 3D model): a path label, a Browse (filtered FileDialog) and Clear.
func _add_resource_path(label_text: String, value: String, filter: String, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var path_lbl := Label.new()
	path_lbl.text = value if value != "" else "(none)"
	path_lbl.clip_text = true
	path_lbl.custom_minimum_size = Vector2(160, 0)
	path_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_lbl.add_theme_color_override("font_color", Color(0.75, 0.8, 0.85))
	row.add_child(path_lbl)
	var browse := Button.new()
	browse.text = "Browse"
	browse.pressed.connect(func() -> void: _pick_resource(filter, setter, path_lbl))
	row.add_child(browse)
	var clear := Button.new()
	clear.text = "✕"
	clear.pressed.connect(func() -> void: _clear_resource(setter, path_lbl))
	row.add_child(clear)


func _pick_resource(filter: String, setter: Callable, path_lbl: Label) -> void:
	_open_file_dialog("Pick File", filter, func(path: String) -> void: _on_resource_picked(path, setter, path_lbl))


func _on_resource_picked(path: String, setter: Callable, path_lbl: Label) -> void:
	setter.call(path)
	path_lbl.text = path
	_after_field_change()


func _clear_resource(setter: Callable, path_lbl: Label) -> void:
	setter.call("")
	path_lbl.text = "(none)"
	_after_field_change()


func _make_small_button(parent: Control, text: String, on_pressed: Callable) -> void:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 13)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(on_pressed)
	parent.add_child(btn)


# ──────────────────────────────────────────────────────────────────────────
# Asset loader — the in-game 2D-image picker (replaces the OS file dialog for the background and the
# 2D portrait). A modal overlay hosting the shared AssetPickerGrid scoped to images: a thumbnail
# selection grid with the catalog's Source / Category / Search filter bar, mirroring the profile-picture
# selection grid. A click hands the picked image's res:// path to the pending callback and closes.
# ──────────────────────────────────────────────────────────────────────────

func _open_image_picker(title: String, on_selected: Callable) -> void:
	_close_image_picker()
	_image_pick_callback = on_selected

	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_image_picker_overlay = overlay

	# Dimmed backdrop; a click off the modal dismisses it without picking.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.7)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(_on_image_picker_backdrop_input)
	overlay.add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 120
	frame.offset_top = 80
	frame.offset_right = -120
	frame.offset_bottom = -80
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.07, 0.07, 0.09, 1.0)
	frame_style.border_color = Color(0.8, 0.6, 0.0, 0.85)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(10)
	frame_style.content_margin_left = 16
	frame_style.content_margin_right = 16
	frame_style.content_margin_top = 12
	frame_style.content_margin_bottom = 12
	frame.add_theme_stylebox_override("panel", frame_style)
	overlay.add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	col.add_child(header)
	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	header.add_child(title_lbl)
	var hint := Label.new()
	hint.text = "Click a picture to use it."
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	header.add_child(hint)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sp)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	MenuStyle.style_menu_button(cancel_btn, 16, 120, 36)
	cancel_btn.pressed.connect(_close_image_picker)
	header.add_child(cancel_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)

	# Scope to 2D IMAGE assets across every layer (all card art + each layer's 2D art). No Upload — the
	# author picks from images already in the project. Configured before entering the tree so the grid's
	# _ready builds the images view directly (the established pattern; see card_editor_controller).
	var picker := AssetPickerGrid.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.thumb_size = Vector2(96, 96)
	picker.configure_catalog([AssetCatalog.AssetType.IMAGE], [], false)
	picker.image_selected.connect(_on_image_picker_selected)
	scroll.add_child(picker)


func _on_image_picker_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close_image_picker()


## A grid cell was clicked: hand the picked image's res:// path to the pending callback (which loads it
## into a Texture2D and assigns it), then close the modal. Path-less entries (in-memory mod art that
## can't be referenced from a saved .tres) are ignored.
func _on_image_picker_selected(path: String) -> void:
	var cb: Callable = _image_pick_callback
	_close_image_picker()
	if path != "" and cb.is_valid():
		cb.call(path)


func _close_image_picker() -> void:
	if _image_picker_overlay != null and is_instance_valid(_image_picker_overlay):
		_image_picker_overlay.queue_free()
	_image_picker_overlay = null
	_image_pick_callback = Callable()


# ──────────────────────────────────────────────────────────────────────────
# File dialog (audio + 3D-model path fields)
# ──────────────────────────────────────────────────────────────────────────

func _open_file_dialog(title: String, filter: String, on_selected: Callable) -> void:
	if _file_dialog != null and is_instance_valid(_file_dialog):
		_file_dialog.queue_free()
	_file_callback = on_selected
	_file_dialog = FileDialog.new()
	_file_dialog.title = title
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_RESOURCES
	_file_dialog.filters = PackedStringArray([filter])
	_file_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_file_dialog.file_selected.connect(_on_file_dialog_selected)
	_file_dialog.canceled.connect(_close_file_dialog)
	add_child(_file_dialog)
	_file_dialog.popup_centered(Vector2i(900, 600))


func _on_file_dialog_selected(path: String) -> void:
	if _file_callback.is_valid():
		_file_callback.call(path)
	_close_file_dialog()


func _close_file_dialog() -> void:
	if _file_dialog != null and is_instance_valid(_file_dialog):
		_file_dialog.queue_free()
	_file_dialog = null
	_file_callback = Callable()


# ──────────────────────────────────────────────────────────────────────────
# Misc
# ──────────────────────────────────────────────────────────────────────────

func _music_path() -> String:
	if _working == null or _working.music == null:
		return ""
	return _working.music.resource_path


func _slugify(s: String) -> String:
	var out: String = ""
	for ch: String in s.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			out += "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	return out.trim_prefix("_").trim_suffix("_")


func _set_status(text: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color",
		Color(0.95, 0.55, 0.35) if is_error else Color(0.7, 0.85, 0.7))


func _on_close_pressed() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	# Esc closes — but not while a full-preview player is up (it handles its own Esc to skip).
	if _preview_player != null and is_instance_valid(_preview_player):
		return
	if not (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE):
		return
	# While the asset-loader modal is open, Esc dismisses IT first (not the whole editor).
	if _image_picker_overlay != null and is_instance_valid(_image_picker_overlay):
		get_viewport().set_input_as_handled()
		_close_image_picker()
		return
	get_viewport().set_input_as_handled()
	_on_close_pressed()
