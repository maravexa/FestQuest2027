## TDLevelSelectController — the Quick Play screen: every IconsTD level is freely playable
## here (no campaign gating), listed as a scrollable column of buttons. Emits
## level_selected(level_id) and back_requested; the host shows/hides it and listens.
class_name TDLevelSelectController
extends PanelContainer

signal level_selected(level_id: StringName)
signal back_requested

var _list: VBoxContainer = null
var _profile_bar: ProfileBar = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_profile_bar = ProfileBar.new()
	_profile_bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TOWER ROSTER",
		[Constants.Season.S25])
	_profile_bar.game_context = DevCheats.Game.ICONS_TD
	add_child(_profile_bar)

func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var row: HBoxContainer = HBoxContainer.new()
	frame.add_child(row)

	var left: Control = Control.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	row.add_child(left)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 18)
	row.add_child(column)

	var right: Control = Control.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	row.add_child(right)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "QUICK PLAY", 84)
	column.add_child(title)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 16)
	scroll.add_child(_list)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn, 28, 240, 64)
	MenuStyle.style_back_button(back_btn)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	_populate()

func refresh() -> void:
	_populate()

func _populate() -> void:
	if _list == null:
		return
	for child: Node in _list.get_children():
		child.queue_free()
	for lvl: Dictionary in TDLevelLibrary.get_levels():
		var level_id: StringName = lvl["id"]
		var stars: int = IconsTDSaveManager.get_stars(level_id)
		var label: String = "%s   %s" % [str(lvl.get("display_name", "Level")), _stars_text(stars)]
		var btn: Button = Button.new()
		btn.text = label
		MenuStyle.style_menu_button(btn, 28, 400, 72)
		btn.size_flags_horizontal = Control.SIZE_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(func() -> void: level_selected.emit(level_id))
		_list.add_child(btn)

func _stars_text(stars: int) -> String:
	if stars <= 0:
		return ""
	var s: String = ""
	for i: int in range(3):
		s += "★" if i < stars else "☆"
	return s
