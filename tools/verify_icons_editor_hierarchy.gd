extends Node
## Real Fest Quest title -> Card Editor checks. Keep every profile and capture off the user desktop.

const Hierarchy := preload("res://shared/ui/design/editor_hierarchy.gd")
const TITLE := "res://ff27/scenes/main_menu.tscn"
var _root := ""
var _baseline := false
var _checks := 0
var _failures := 0


func _ready() -> void:
	_root = OS.get_environment("FQ_ICONS_HIERARCHY_ROOT")
	if _root.is_empty() or not OS.get_user_data_dir().begins_with(_root + "/"):
		push_error("Provide a disposable XDG tree under FQ_ICONS_HIERARCHY_ROOT.")
		get_tree().quit(2)
		return
	_baseline = "--baseline" in OS.get_cmdline_user_args()
	_run.call_deferred()


func _run() -> void:
	var tree := get_tree()
	var window := get_window()
	if not ProfileMgr.has_profile():
		ProfileMgr.create_profile("Disposable Icons QA", "res://icons_tcg/data/test/test_player_deck.tres")
	DevTools.set_dev_tools_enabled(true)
	window.mode = Window.MODE_WINDOWED
	window.size = Vector2i(1920, 1080)
	tree.current_scene = null
	tree.change_scene_to_file(TITLE)
	await tree.scene_changed
	await _frames()
	var menu: Node = tree.current_scene
	var entry := _button(menu, "Card Editor")
	if not _check(entry != null and entry.is_visible_in_tree(), "actual title Card Editor action exists"):
		tree.quit(1)
		return
	await _click(entry)
	var editor := menu.get_node_or_null(^"CardEditor") as CardEditorController
	if not _check(editor != null, "raw pointer opens actual title Card Editor"):
		tree.quit(1)
		return
	await _frames()
	_check(editor._edit_mode == editor.EditMode.IDENTITY, "identity is initial section")
	_check(editor._preview_host.is_visible_in_tree() and editor._preview_host.size.x > 300.0, "card preview remains prominent at desktop size")
	if not _baseline:
		_check(editor._active_region == &"name", "initial highlighted card region agrees with current section")
		_check_groups(editor)
	var fixture := CardDatabase.get_card(&"mg_arch_mage_mara")
	_check(fixture != null, "shipped card is available for representative presentation")
	if fixture != null:
		editor.request_edit_card(fixture)
		await _frames()
	await _shot("identity-1920x1080")

	var field: LineEdit = editor._name_input
	var selector: OptionButton = editor._workspace.sections
	field.text = "Hierarchy QA"
	field.text_changed.emit(field.text)
	await _frames(3)
	_check(editor.get_preview_definition().card_name == "Hierarchy QA", "real field still updates the live definition")
	if fixture != null:
		field.text = fixture.card_name
		field.text_changed.emit(field.text)

	# UI navigation goes through the real dropdown's own popup rather than invoking a section callback.
	selector.grab_focus()
	await _key(KEY_ENTER)
	var opened: bool = selector.get_popup().visible or (selector is ThemedDropdown and selector._custom_popup_open)
	_check(opened, "keyboard opens actual editor category choice")
	await _key(KEY_DOWN)
	await _key(KEY_ENTER)
	if not _baseline:
		_check(editor._edit_mode == editor.EditMode.ABILITY_ATK and selector.has_focus(),
			"keyboard selects Attack from Identity and returns focus to the category choice")
	if editor._edit_mode != editor.EditMode.ABILITY_ATK:
		# Still gather the evidence if an older baseline uses a different popup walk.
		if selector.get_popup().visible:
			selector.get_popup().hide()
		editor._workspace.section_selected.emit(editor.EditMode.ABILITY_ATK)
	await _frames()
	_check(editor._mode_atk.is_visible_in_tree(), "attack form is visible")
	await _shot("attack-1920x1080")

	if not _baseline:
		_check_foldout(editor)
		var styles := selector.get_theme_stylebox("normal") as StyleBoxFlat
		var outline := selector.get_theme_stylebox("focus") as StyleBoxFlat
		_check(styles != null and styles.border_width_bottom == 3 and outline != null and outline.bg_color.a == 0.0 and outline.border_color != styles.border_color,
			"active category underline and keyboard outline are visually distinct")
		_check(editor._mode_atk.follow_focus, "attack inspector scroll follows focus")
		var name_focused := editor._atk_data.ability_name_input as LineEdit
		name_focused.grab_focus()
		await _key(KEY_TAB)
		_check(get_viewport().gui_get_focus_owner() != null and editor._mode_atk.is_ancestor_of(get_viewport().gui_get_focus_owner()), "Tab stays among the next actual attack fields")

	window.size = Vector2i(1024, 600)
	await _frames(25)
	editor._workspace.section_selected.emit(editor.EditMode.IDENTITY)
	await _frames()
	var body := editor._mode_identity.get_global_rect()
	var visible_rect := get_viewport().get_visible_rect().grow(1.0)
	_check(visible_rect.encloses(body), "smaller landscape inspector fits inside the viewport")
	var input := editor._name_input.get_global_rect()
	_check(input.position.x >= body.position.x and input.end.x <= body.end.x + 1.0, "name value fits within the smaller inspector")
	await _shot("identity-1024x600")

	for size in [Vector2i(800, 360), Vector2i(360, 800)]:
		window.content_scale_size = size
		window.size = size
		await _frames(25)
		var extent := get_viewport().get_visible_rect().grow(1.0)
		_check(extent.encloses(editor._mode_identity.get_global_rect()), "compact inspector contained at %s" % size)
		var framed := editor._mode_identity.get_global_rect().grow(1.0)
		_check(framed.encloses(editor._name_input.get_global_rect()), "stacked compact value readable at %s" % size)
		if not _baseline:
			_check_groups(editor)
	print("FQ_ICONS_HIERARCHY %s checks, %s failures" % [_checks, _failures])
	tree.quit(0 if _failures == 0 else 1)


func _check_groups(editor: CardEditorController) -> void:
	var form := editor._mode_identity.get_child(0) as VBoxContainer
	_check(form.get_child_count() == 4, "identity has four visible categories")
	var all_usable := true
	for child in form.get_children():
		var panel := child as PanelContainer
		if panel == null:
			all_usable = false
			continue
		var title := panel.get_node_or_null(^"VBoxContainer/GroupHeading") as Label
		if title == null:
			title = panel.find_child("GroupHeading", true, false) as Label
		var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
		all_usable = all_usable and title != null and style != null and style.border_width_left >= 3
		if title != null and style != null:
			all_usable = all_usable and Hierarchy.contrast_ratio(title.get_theme_color("font_color"), style.bg_color) >= Hierarchy.MIN_TEXT_CONTRAST
	_check(all_usable, "all category titles have visible boundaries and readable contrast")
	var label := editor._name_input.get_parent().get_child(0) as Label
	_check(label.get_theme_color("font_color") == Hierarchy.FIELD_LABEL and editor._name_input.get_theme_color("font_color") == Hierarchy.VALUE,
		"field captions and editable values have separate colors")


func _check_foldout(editor: CardEditorController) -> void:
	var ancestor: Node = editor._atk_data.sound_effect
	var toggle: Button
	while ancestor != null and ancestor != editor._mode_atk:
		var sibling := ancestor.get_node_or_null(^"GroupToggle") as Button
		if sibling != null:
			toggle = sibling
			break
		ancestor = ancestor.get_parent()
	if not _check(toggle != null and toggle.text.contains("Projectiles, particles & audio"),
		"projectiles, particles and audio retain a named group and its real sound input"):
		return
	var body := toggle.get_parent().get_child(1) as Control
	_check(toggle.text.begins_with("−") and body.visible, "expanded group has a visible minus and shows its contents")
	toggle.button_pressed = false
	_check(toggle.text.begins_with("+") and not body.visible, "collapsed group has a visible plus and hides its contents")
	toggle.button_pressed = true
	_check(body.visible and toggle.text.begins_with("−"), "re-opening a group retains its contents")


func _frames(n := 12) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := _root.path_join(label + ".png")
	_check(get_viewport().get_texture().get_image().save_png(path) == OK, "saved native screenshot " + label)


func _check(ok: bool, label: String) -> bool:
	_checks += 1
	if ok:
		print("FQ_ICONS_HIERARCHY PASS " + label)
	else:
		_failures += 1
		push_error("FQ_ICONS_HIERARCHY FAIL " + label)
	return ok


func _button(parent: Node, label: String) -> Button:
	for child in parent.get_children():
		if child is Button and child.text == label:
			return child
		var found := _button(child, label)
		if found != null:
			return found
	return null


func _click(button: Button) -> void:
	var at := button.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = at
		event.global_position = at
		get_viewport().push_input(event, true)
	await _frames()


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		get_viewport().push_input(event, true)
	await _frames(5)
