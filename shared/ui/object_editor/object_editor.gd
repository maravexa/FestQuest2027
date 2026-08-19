## ObjectEditor — the shared, dev-only 3D Object Editor overlay.
##
## A rapid-prototyping tool to understand the project's 3D assets at a glance: it fetches EVERY .glb /
## .gltf in the project (GlbLibrary), lists them by category, and for the selected one shows
##   • a DETAIL pane — its metadata + game data (geometry / draw-call + triangle scene-cost vs the
##     CLAUDE.md per-prop budget, materials, rig + bone names, baked animation clips), and
##   • a VIEWER pane — the model in a live 3D viewport you can orbit (drag), zoom (wheel) and pan
##     (right-drag), with an animations dropdown along the bottom that fetches ALL animations in the
##     project and lets you preview any whose rig matches this object on the object itself.
##
## The animation matching reuses HumanoidAnimator end-to-end: rig_match_fraction() ranks every project
## animation source against the selected model's skeleton, and a compatible clip is merged + retargeted
## onto the model (add_animation_glb) and played by name (play_named) — the same rig-aware path the
## overworld player and the minigame units use, so what you preview here is exactly what gameplay gets.
##
## Drop-in overlay, mirroring ThemeEditor: ObjectEditor.open_for(host) instantiates the scene into the
## host's viewport (so it floats over the title screen, an overworld pause, or any minigame pause) and
## runs while the tree is paused (PROCESS_MODE_ALWAYS). Esc or Close dismisses it; emits `closed`.
## Self-contained within shared/ — depends only on GlbLibrary, HumanoidAnimator and MenuStyle.
class_name ObjectEditor
extends Control

signal closed

## A model's rig must share at least this fraction of its bones with an animation source for that
## source's clips to be offered as previewable (mirrors HumanoidAnimator.RIG_MATCH_THRESHOLD).
const COMPAT_THRESHOLD: float = 0.5

# Camera framing / control tuning.
const DEFAULT_YAW: float = 0.6
const DEFAULT_PITCH: float = -0.32
const PITCH_MIN: float = -1.45
const PITCH_MAX: float = 1.45
const ORBIT_SENS: float = 0.01
const PAN_SENS: float = 0.0016
const ZOOM_STEP: float = 0.88
const TURNTABLE_SPEED: float = 0.7

# Model index.
var _all_models: Array[Dictionary] = []
var _filtered: Array[Dictionary] = []
var _category_filter: String = ""       # "" = all
var _search_text: String = ""
var _current_path: String = ""
## Bumped per selection; an in-flight background model load from a superseded selection sees
## the newer value on resume and discards itself.
var _select_generation: int = 0

# Chrome.
var _list: ItemList
var _category_dropdown: OptionButton
var _search_field: LineEdit
var _count_label: Label
var _detail_text: RichTextLabel

# Viewer.
var _preview: ModelPreviewViewport = null
var _viewport: SubViewport
var _cam: Camera3D
var _world_root: Node3D
var _model: Node3D = null
var _animator: HumanoidAnimator = null

# Orbit state.
var _yaw: float = DEFAULT_YAW
var _pitch: float = DEFAULT_PITCH
var _distance: float = 4.0
var _focus: Vector3 = Vector3.ZERO
var _dist_min: float = 0.5
var _dist_max: float = 30.0
var _home_distance: float = 4.0
var _home_focus: Vector3 = Vector3.ZERO
var _turntable: bool = false

# Animation controls.
var _anim_dropdown: OptionButton
var _anim_status: Label
var _pause_btn: Button
var _turntable_btn: Button
var _show_incompatible: bool = false
## Bumped on every dropdown rebuild so a deferred (post-index) populate of a since-changed model bails.
var _anim_token: int = 0
## The actual clip name currently previewing ("" = none). One-shot clips don't loop natively, so the
## player's animation_finished re-issues this so the preview repeats for study (non-mutating).
var _preview_clip: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	# UI tool: ensure the cursor is free regardless of which host opened us (the overworld captures it).
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_all_models = GlbLibrary.scan_models()
	_build_ui()
	_rebuild_list()
	if not _filtered.is_empty():
		_list.select(0)
		_select_model(0)
	else:
		_detail_text.text = "[i]No .glb / .gltf model files found under res://.[/i]"


## Convenience entry point — instantiate the editor over `host`'s screen and show it. Returns the
## instance. Mirrors ThemeEditor.open_for, but mounts on a dedicated high CanvasLayer so it draws above
## hosts that themselves live on a CanvasLayer (the overworld pause sits at layer 100); closing frees
## that wrapper layer with it.
static func open_for(host: Node) -> ObjectEditor:
	var editor: ObjectEditor = (load("res://shared/ui/object_editor/object_editor.tscn") as PackedScene).instantiate() as ObjectEditor
	var layer := CanvasLayer.new()
	layer.name = "ObjectEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


# ──────────────────────────────────────────────────────────────────────────
# UI construction
# ──────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.7)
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

	_build_top_bar(col)
	col.add_child(HSeparator.new())
	_build_body(col)


func _build_top_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var title := Label.new()
	title.text = "3D OBJECT EDITOR"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	bar.add_child(title)

	var dev_tag := Label.new()
	dev_tag.text = "dev tool"
	dev_tag.add_theme_font_size_override("font_size", 13)
	dev_tag.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	dev_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(dev_tag)

	var cat_label := Label.new()
	cat_label.text = "Category:"
	cat_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cat_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	bar.add_child(cat_label)

	_category_dropdown = ThemedDropdown.new()
	_category_dropdown.custom_minimum_size = Vector2(170, 0)
	_category_dropdown.add_item("All")
	_category_dropdown.set_item_metadata(0, "")
	for c: String in GlbLibrary.categories():
		var i: int = _category_dropdown.item_count
		_category_dropdown.add_item(c)
		_category_dropdown.set_item_metadata(i, c)
	_category_dropdown.item_selected.connect(_on_category_selected)
	bar.add_child(_category_dropdown)

	_search_field = LineEdit.new()
	_search_field.placeholder_text = "Search…"
	_search_field.custom_minimum_size = Vector2(180, 0)
	_search_field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search_field.text_changed.connect(_on_search_changed)
	bar.add_child(_search_field)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_count_label = Label.new()
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	bar.add_child(_count_label)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_menu_button(close_btn, 16, 130, 36)
	close_btn.pressed.connect(_on_close_pressed)
	bar.add_child(close_btn)


func _build_body(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)

	# Left — the object list.
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(250, 0)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_list_selected)
	body.add_child(_list)

	# Middle — the detail pane.
	var detail_frame := PanelContainer.new()
	detail_frame.custom_minimum_size = Vector2(320, 0)
	detail_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MenuStyle.apply_popup_panel(detail_frame, Color(0.35, 0.4, 0.5, 0.6))
	body.add_child(detail_frame)

	var detail_scroll := ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_frame.add_child(detail_scroll)

	_detail_text = RichTextLabel.new()
	_detail_text.bbcode_enabled = true
	_detail_text.fit_content = true
	_detail_text.scroll_active = false
	_detail_text.custom_minimum_size = Vector2(300, 0)
	_detail_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_text.add_theme_color_override("default_color", Color(0.85, 0.87, 0.92))
	detail_scroll.add_child(_detail_text)

	# Right — the viewer pane (+ animation controls along the bottom).
	body.add_child(_build_viewer_column())


func _build_viewer_column() -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var viewer_frame := PanelContainer.new()
	viewer_frame.custom_minimum_size = Vector2(360, 320)
	viewer_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewer_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MenuStyle.apply_popup_panel(viewer_frame, Color(0.35, 0.4, 0.5, 0.6))
	viewer_frame.clip_contents = true
	viewer_frame.gui_input.connect(_on_viewer_input)
	column.add_child(viewer_frame)

	# Shared model-preview rig (SubViewport + own World3D + key/fill lights + neutral env + camera + content
	# root). We drive its camera from our own orbit state below; the mouse falls through to viewer_frame.
	_preview = ModelPreviewViewport.new()
	_preview.set_background_color(Color(0.10, 0.11, 0.14))
	_preview.set_ambient(Color(0.5, 0.52, 0.58), 1.0)
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Let mouse fall through to viewer_frame, which drives orbit / zoom / pan.
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewer_frame.add_child(_preview)
	_viewport = _preview.sub_viewport
	_cam = _preview.camera
	_world_root = _preview.subject_root

	var hint := Label.new()
	hint.text = "Drag to orbit · Wheel to zoom · Right-drag to pan"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	column.add_child(hint)

	column.add_child(_build_anim_row())
	return column


func _build_anim_row() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	var anim_label := Label.new()
	anim_label.text = "Animation:"
	anim_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	anim_label.add_theme_color_override("font_color", Color(0.8, 0.84, 0.92))
	row.add_child(anim_label)

	_anim_dropdown = ThemedDropdown.new()
	_anim_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_anim_dropdown.item_selected.connect(_on_anim_selected)
	row.add_child(_anim_dropdown)

	_pause_btn = Button.new()
	_pause_btn.text = "Pause"
	MenuStyle.style_menu_button(_pause_btn, 15, 92, 34)
	_pause_btn.pressed.connect(_on_pause_pressed)
	row.add_child(_pause_btn)

	var stop_btn := Button.new()
	stop_btn.text = "Stop"
	MenuStyle.style_menu_button(stop_btn, 15, 78, 34)
	stop_btn.pressed.connect(_on_stop_pressed)
	row.add_child(stop_btn)

	_turntable_btn = Button.new()
	_turntable_btn.text = "Turntable: Off"
	MenuStyle.style_menu_button(_turntable_btn, 15, 140, 34)
	_turntable_btn.pressed.connect(_on_turntable_pressed)
	row.add_child(_turntable_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset View"
	MenuStyle.style_menu_button(reset_btn, 15, 116, 34)
	reset_btn.pressed.connect(_on_reset_view)
	row.add_child(reset_btn)

	var incompat := CheckBox.new()
	incompat.text = "Show incompatible"
	incompat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	incompat.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	incompat.toggled.connect(_on_show_incompatible_toggled)
	row.add_child(incompat)

	_anim_status = Label.new()
	_anim_status.add_theme_font_size_override("font_size", 13)
	_anim_status.add_theme_color_override("font_color", Color(0.6, 0.66, 0.78))
	box.add_child(_anim_status)
	return box


# ──────────────────────────────────────────────────────────────────────────
# Object list + filtering
# ──────────────────────────────────────────────────────────────────────────

func _rebuild_list() -> void:
	_filtered.clear()
	var needle: String = _search_text.strip_edges().to_lower()
	for m: Dictionary in _all_models:
		if _category_filter != "" and String(m["category"]) != _category_filter:
			continue
		if needle != "" and not String(m["name"]).to_lower().contains(needle):
			continue
		_filtered.append(m)
	_list.clear()
	for m: Dictionary in _filtered:
		var idx: int = _list.item_count
		_list.add_item(String(m["name"]))
		_list.set_item_tooltip(idx, "%s\n%s" % [m["category"], m["path"]])
	_count_label.text = "%d / %d models" % [_filtered.size(), _all_models.size()]


func _on_category_selected(index: int) -> void:
	_category_filter = String(_category_dropdown.get_item_metadata(index))
	_rebuild_list()


func _on_search_changed(text: String) -> void:
	_search_text = text
	_rebuild_list()


func _on_list_selected(index: int) -> void:
	_select_model(index)


# ──────────────────────────────────────────────────────────────────────────
# Model loading + viewer
# ──────────────────────────────────────────────────────────────────────────

func _select_model(index: int) -> void:
	if index < 0 or index >= _filtered.size():
		return
	var entry: Dictionary = _filtered[index]
	_current_path = String(entry["path"])
	_clear_model()

	# Background-load the GLB so flicking down the list never stalls the frame on a heavy
	# model. The generation guard discards this load if a newer selection (or a rebuild)
	# superseded it while the file was still reading.
	_select_generation += 1
	var generation: int = _select_generation
	var packed: PackedScene = null
	if ResourceLoader.exists(_current_path):
		_detail_text.text = "[b]%s[/b]\n[color=#888]%s[/color]\n\n[color=#888]Loading…[/color]" % [_bb(String(entry["name"])), _bb(_current_path)]
		packed = await ThreadedLoads.load_async(get_tree(), _current_path, "PackedScene") as PackedScene
		if not is_inside_tree() or generation != _select_generation:
			return
	var model: Node3D = null
	if packed != null:
		model = packed.instantiate() as Node3D
	if model == null:
		_detail_text.text = "[b]%s[/b]\n[color=#888]%s[/color]\n\n[color=#e7836f]Could not load this model.[/color]" % [_bb(String(entry["name"])), _bb(_current_path)]
		_anim_dropdown.clear()
		_anim_status.text = ""
		return

	_model = model
	# Describe BEFORE attaching the animator: the detail pane should report what the FILE actually
	# ships (e.g. the Universal Base characters bake 0 clips), while attach() may synthesise a player
	# and merge supplemental packs — what's then playable is shown in the dropdown, not the detail pane.
	var meta: Dictionary = GlbLibrary.describe_model(model)
	_world_root.add_child(model)
	# Attach the shared animator (null for a static mesh) so humanoids/creatures idle and external
	# rig-compatible clips can be merged + previewed exactly as gameplay drives them.
	_animator = HumanoidAnimator.attach(model)
	_preview_clip = ""
	# Re-issue a finished one-shot so previews loop for study (locomotion clips loop natively and never
	# fire this). The player is fresh per model, so the prior connection died with the freed old model.
	if _animator != null and _animator.get_player() != null:
		_animator.get_player().animation_finished.connect(_on_preview_finished)

	_frame_model(meta["aabb"])
	_detail_text.text = _format_detail(entry, meta)
	_refresh_anim_options()


func _clear_model() -> void:
	_animator = null
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
	_model = null


## Parks the orbit at a 3/4 view framed to the model's native AABB, and records it as the reset home.
func _frame_model(aabb: AABB) -> void:
	_focus = aabb.get_center()
	var diag: float = aabb.size.length()
	if diag <= 0.0001:
		diag = 1.0
	_distance = diag * 1.4
	_dist_min = diag * 0.12
	_dist_max = diag * 7.0
	_yaw = DEFAULT_YAW
	_pitch = DEFAULT_PITCH
	_home_distance = _distance
	_home_focus = _focus
	_update_camera()


func _update_camera() -> void:
	if _cam == null:
		return
	var basis: Basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam.position = _focus + basis * Vector3(0.0, 0.0, _distance)
	_cam.look_at(_focus, Vector3.UP)
	_cam.near = maxf(0.01, _distance * 0.01)
	_cam.far = _distance * 4.0 + 100.0


func _on_viewer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom(ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom(1.0 / ZOOM_STEP)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= mm.relative.x * ORBIT_SENS
			_pitch = clampf(_pitch - mm.relative.y * ORBIT_SENS, PITCH_MIN, PITCH_MAX)
			_update_camera()
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var basis: Basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
			_focus += basis * Vector3(-mm.relative.x, mm.relative.y, 0.0) * (_distance * PAN_SENS)
			_update_camera()


func _zoom(factor: float) -> void:
	_distance = clampf(_distance * factor, _dist_min, _dist_max)
	_update_camera()


func _process(delta: float) -> void:
	if _turntable:
		_yaw += TURNTABLE_SPEED * delta
		_update_camera()


# ──────────────────────────────────────────────────────────────────────────
# Detail pane formatting
# ──────────────────────────────────────────────────────────────────────────

func _format_detail(entry: Dictionary, meta: Dictionary) -> String:
	var bb: String = ""
	bb += "[b][font_size=20]%s[/font_size][/b]\n" % _bb(String(entry["name"]))
	bb += "[color=#888]%s[/color]\n" % _bb(String(entry["path"]))
	bb += "Category: [color=#cdd6a0]%s[/color]   ·   %s\n\n" % [_bb(String(entry["category"])), String(entry["ext"]).to_upper()]

	bb += "[b]Geometry / scene cost[/b]\n"
	bb += "Meshes (≈ draw calls): %s\n" % _budget_span(int(meta["mesh_count"]), GlbLibrary.PROP_BUDGET_MESHES, false)
	bb += "Surfaces: %d\n" % int(meta["surface_count"])
	bb += "Triangles: %s\n" % _budget_span(int(meta["triangle_count"]), GlbLibrary.PROP_BUDGET_TRIANGLES, true)
	bb += "Total nodes: %d\n" % int(meta["node_count"])
	bb += "[color=#777]per-prop budget (CLAUDE.md): ≤ %d meshes, ≤ %s tris[/color]\n" % [GlbLibrary.PROP_BUDGET_MESHES, _fmt_int(GlbLibrary.PROP_BUDGET_TRIANGLES)]
	var ext: Vector3 = (meta["aabb"] as AABB).size
	bb += "Bounds W×H×D: %.2f × %.2f × %.2f m\n\n" % [ext.x, ext.y, ext.z]

	var mats: Array = meta["material_names"]
	bb += "[b]Materials[/b] (%d)\n" % mats.size()
	if mats.is_empty():
		bb += "  [color=#777](none / vertex-coloured)[/color]\n"
	else:
		for m: Variant in mats:
			bb += "  • %s\n" % _bb(String(m))
	bb += "\n"

	bb += "[b]Rig[/b]\n"
	if bool(meta["has_skeleton"]):
		var bone_names: PackedStringArray = meta["bone_names"]
		bb += "Skeleton: [color=#9fd0a0]%d bones[/color] — %s\n" % [int(meta["bone_count"]), GlbLibrary.rig_family(bone_names)]
		bb += "[color=#9aa3b2]%s[/color]\n\n" % _join_first(bone_names, 18)
	else:
		bb += "[color=#777]No skeleton (static mesh)[/color]\n\n"

	var clips: Array = meta["animation_clips"]
	bb += "[b]Baked animations[/b] (%d)\n" % clips.size()
	if clips.is_empty():
		bb += "  [color=#777](none baked into this file)[/color]\n"
	else:
		var shown: int = 0
		for c: Variant in clips:
			if shown >= 48:
				bb += "  [color=#777]…and %d more[/color]\n" % (clips.size() - shown)
				break
			var cd: Dictionary = c
			bb += "  • %s  [color=#777](%.2fs)[/color]\n" % [_bb(_base_clip_name(String(cd["name"]))), float(cd["length"])]
			shown += 1
	return bb


func _budget_span(value: int, budget: int, commas: bool) -> String:
	var disp: String = _fmt_int(value) if commas else str(value)
	if value <= budget:
		return "[color=#7fd17f]%s[/color]" % disp
	return "[color=#e7836f]%s[/color] [color=#777](over per-prop budget)[/color]" % disp


func _fmt_int(n: int) -> String:
	var s: String = str(n)
	var out: String = ""
	var c: int = 0
	for i: int in range(s.length() - 1, -1, -1):
		out = s[i] + out
		c += 1
		if c % 3 == 0 and i > 0:
			out = "," + out
	return out


func _join_first(names: PackedStringArray, limit: int) -> String:
	var parts: Array[String] = []
	for i: int in mini(names.size(), limit):
		parts.append(_bb(names[i]))
	var joined: String = ", ".join(parts)
	if names.size() > limit:
		joined += ", …"
	return joined


## Escapes a dynamic string for safe insertion into the detail pane's BBCode: a literal "[" (e.g. the
## "[Standard]" in a base-character export path) is replaced with RichTextLabel's "[lb]" escape so it
## is shown verbatim instead of being parsed as a tag.
func _bb(s: String) -> String:
	return s.replace("[", "[lb]")


## Strips a clip name down to its display base: drops a "Library/" and an "Armature|" prefix
## ("CharacterArmature|Run" → "Run"). A tiny display-only mirror of HumanoidClipMap's matching base.
func _base_clip_name(clip: String) -> String:
	var s: String = clip
	var slash: int = s.rfind("/")
	if slash >= 0:
		s = s.substr(slash + 1)
	var bar: int = s.rfind("|")
	if bar >= 0:
		s = s.substr(bar + 1)
	return s


# ──────────────────────────────────────────────────────────────────────────
# Animation dropdown + playback
# ──────────────────────────────────────────────────────────────────────────

## Rebuilds the dropdown: a Rest entry, this model's own clips, then (after the one-time project
## animation index) every rig-compatible source's clips, and — when toggled — the incompatible ones
## shown disabled. The own clips populate immediately; the external scan may defer one frame so the
## "indexing…" hint paints first.
func _refresh_anim_options() -> void:
	_anim_token += 1
	var token: int = _anim_token
	_anim_dropdown.clear()
	_add_anim_item("— Rest / None —", {"kind": "none"})

	var player: AnimationPlayer = _animator.get_player() if _animator != null else null
	if player != null:
		var own: PackedStringArray = player.get_animation_list()
		if own.size() > 0:
			_anim_dropdown.add_separator("This model (%d)" % own.size())
			for cn: String in own:
				_add_anim_item(_base_clip_name(cn), {"kind": "own", "clip": cn})
	_select_default_anim()

	var skel: Skeleton3D = _animator.get_skeleton() if _animator != null else null
	if skel == null:
		_anim_status.text = "No skeleton — only this model's own clips apply." if player != null else "No animations on this model."
		return
	if GlbLibrary.anim_index_ready():
		_populate_external_anims(token)
	else:
		# First skeletal model this session — building the project animation index loads every GLB once
		# and briefly blocks. Let the hint paint first via a short (pause-proof) timer, then scan.
		_anim_status.text = "Indexing project animations… (one-time)"
		get_tree().create_timer(0.05).timeout.connect(_populate_external_anims.bind(token))


func _populate_external_anims(token: int) -> void:
	if token != _anim_token:
		return  # the selected model changed since this was scheduled — its dropdown is stale.
	var skel: Skeleton3D = _animator.get_skeleton() if _animator != null else null
	if skel == null:
		return
	var target: Dictionary = HumanoidAnimator.skeleton_bone_set(skel)
	var sources: Array[Dictionary] = GlbLibrary.animation_sources()
	var compat: int = 0
	for src: Dictionary in sources:
		if String(src["path"]) == _current_path:
			continue
		if HumanoidAnimator.rig_match_fraction(src["bones"], target) < COMPAT_THRESHOLD:
			continue
		compat += 1
		var pct: int = int(round(HumanoidAnimator.rig_match_fraction(src["bones"], target) * 100.0))
		_anim_dropdown.add_separator("%s — %d%% match" % [src["name"], pct])
		for c: Variant in src["clips"]:
			var cd: Dictionary = c
			_add_anim_item(_base_clip_name(String(cd["name"])), {"kind": "ext", "path": src["path"], "clip": cd["name"]})
	if _show_incompatible:
		for src: Dictionary in sources:
			if String(src["path"]) == _current_path:
				continue
			if HumanoidAnimator.rig_match_fraction(src["bones"], target) >= COMPAT_THRESHOLD:
				continue
			var clips: Array = src["clips"]
			if clips.is_empty():
				continue
			_anim_dropdown.add_separator("%s — incompatible rig" % src["name"])
			for c: Variant in clips:
				var cd2: Dictionary = c
				var idx: int = _anim_dropdown.item_count
				_add_anim_item("%s  ✕" % _base_clip_name(String(cd2["name"])), {"kind": "incompat"})
				_anim_dropdown.set_item_disabled(idx, true)

	var bone_names := PackedStringArray()
	for i: int in skel.get_bone_count():
		bone_names.append(skel.get_bone_name(i))
	_anim_status.text = "Rig: %s · %d project anim sources · %d rig-compatible" % [
		GlbLibrary.rig_family(bone_names), sources.size(), compat]


func _add_anim_item(text: String, meta: Dictionary) -> void:
	var idx: int = _anim_dropdown.item_count
	_anim_dropdown.add_item(text)
	_anim_dropdown.set_item_metadata(idx, meta)


## Selects (and applies) a sensible default: an "Idle" own clip if present, else the first own clip,
## else Rest. Does not depend on external sources, so it is stable before the index finishes.
func _select_default_anim() -> void:
	var best: int = 0
	for i: int in _anim_dropdown.item_count:
		var meta: Variant = _anim_dropdown.get_item_metadata(i)
		if not (meta is Dictionary) or (meta as Dictionary).get("kind", "") != "own":
			continue
		if best == 0:
			best = i
		if _base_clip_name(String((meta as Dictionary)["clip"])).to_lower().contains("idle"):
			best = i
			break
	_anim_dropdown.select(best)
	_apply_anim_selection(best)


func _on_anim_selected(index: int) -> void:
	_apply_anim_selection(index)


func _apply_anim_selection(index: int) -> void:
	if index < 0 or index >= _anim_dropdown.item_count:
		return
	var meta: Variant = _anim_dropdown.get_item_metadata(index)
	if not (meta is Dictionary):
		return
	var d: Dictionary = meta
	match String(d.get("kind", "")):
		"none":
			_preview_clip = ""
			if _animator != null and _animator.get_player() != null:
				_animator.get_player().stop()
			_set_playing(false)
		"own":
			_preview_clip = String(d["clip"])
			if _animator != null:
				_animator.play_named(_preview_clip)
			_set_playing(true)
		"ext":
			# Merge + retarget the source's clips onto this rig (idempotent), then play the chosen one.
			_preview_clip = String(d["clip"])
			if _animator != null:
				_animator.add_animation_glb(String(d["path"]))
				_animator.play_named(_preview_clip)
			_set_playing(true)


## A non-looping preview clip just ended — re-issue it so the preview repeats for study. Locomotion
## clips loop natively and never reach here; Stop / Rest clear _preview_clip so this no-ops then.
func _on_preview_finished(anim_name: StringName) -> void:
	if _preview_clip != "" and String(anim_name) == _preview_clip and _animator != null:
		_animator.play_named(_preview_clip)


func _set_playing(playing: bool) -> void:
	if _pause_btn != null:
		_pause_btn.text = "Pause" if playing else "Resume"


func _on_pause_pressed() -> void:
	var p: AnimationPlayer = _animator.get_player() if _animator != null else null
	if p == null:
		return
	if p.is_playing():
		p.pause()
		_pause_btn.text = "Resume"
	else:
		p.play()
		_pause_btn.text = "Pause"


func _on_stop_pressed() -> void:
	_preview_clip = ""
	var p: AnimationPlayer = _animator.get_player() if _animator != null else null
	if p != null:
		p.stop()
	_set_playing(false)


func _on_turntable_pressed() -> void:
	_turntable = not _turntable
	_turntable_btn.text = "Turntable: On" if _turntable else "Turntable: Off"


func _on_reset_view() -> void:
	_focus = _home_focus
	_distance = _home_distance
	_yaw = DEFAULT_YAW
	_pitch = DEFAULT_PITCH
	_update_camera()


func _on_show_incompatible_toggled(on: bool) -> void:
	_show_incompatible = on
	_refresh_anim_options()


# ──────────────────────────────────────────────────────────────────────────
# Close
# ──────────────────────────────────────────────────────────────────────────

func _on_close_pressed() -> void:
	_clear_model()
	closed.emit()
	# open_for() wraps us in a dedicated CanvasLayer — free that so nothing is left behind.
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()


## Escape closes. Handled at the _input phase and consumed (we are the last-added node in the viewport,
## so our _input runs first) — mirrors ThemeEditor, so it intercepts hosts that read Escape themselves.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close_pressed()
