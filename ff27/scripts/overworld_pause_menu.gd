## OverworldPauseMenu — the Overworld's Escape menu. A layer-accented panel (shared MenuStyle popup
## chrome) over a dimmed full-screen catcher, offering Resume, Controls, Performance, and Quit to
## Desktop. The Controls button swaps the menu out for the OverworldControlsPanel (key-rebinding)
## and the Performance button for the OverworldPerformancePanel (live render stats + scene-cost
## profiler); backing out of either returns here.
##
## Emits `resume_requested` (Resume button, or Esc while the main menu is showing),
## `main_menu_requested` (Quit to Main Menu button), and `quit_requested` (Quit to Desktop button);
## the OverworldController owns what those mean (unpause / leave / show the quit confirmation). The Controls sub-screen is handled internally and never bothers the
## controller. Built in code and hosted on the pause CanvasLayer (PROCESS_MODE_ALWAYS) so it keeps
## running while the game tree is paused.
class_name OverworldPauseMenu
extends Control

signal resume_requested
signal main_menu_requested
signal quit_requested
signal vr_requested(map_id: StringName)
signal leave_vr_requested
signal world_pack_requested

## Set true by the controller while the quit confirmation is showing on top, so this menu stops
## acting on Esc (the confirmation dialog owns the key then).
var input_blocked: bool = false

const OVERWORLD_ACCENT := Color("#65dce9")

var _menu_root: Control = null
var _frame: PanelContainer
var _title: Label
var _is_overworld_accent := false
var _controls_panel: OverworldControlsPanel = null
var _video_panel: OverworldVideoPanel = null
var _performance_panel: OverworldPerformancePanel = null
var _resume_button: Button = null
var _vr_launch_buttons: Array[Button] = []
var _leave_vr_button: Button = null
var _pack_button: Button
var _pack_problem: Label

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false

func _build_ui() -> void:
	# --- Main menu (dim catcher + framed button panel) ---
	_menu_root = Control.new()
	_menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_menu_root)

	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_root.add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.add_child(center)

	_frame = PanelContainer.new()
	_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.custom_minimum_size = Vector2(420, 0)
	MenuStyle.apply_popup_panel(_frame)
	center.add_child(_frame)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	_frame.add_child(vbox)

	_title = Label.new()
	_title.text = "Paused"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_title, UITextStandard.Role.TITLE, {"color": MenuStyle.POPUP_BORDER_GOLD})
	vbox.add_child(_title)

	_resume_button = Button.new()
	_resume_button.text = "Resume"
	MenuStyle.style_menu_button(_resume_button, 18, 280, 48)
	_resume_button.pressed.connect(func() -> void: resume_requested.emit())
	vbox.add_child(_resume_button)

	_add_vr_button(vbox, "The Younger Scrolls", FestQuestMapLayer.YOUNGER_SCROLLS_ENTRY)
	_add_vr_button(vbox, "Vampirates", FestQuestMapLayer.VAMPIRATES_ENTRY)
	_leave_vr_button = Button.new()
	_leave_vr_button.text = "Return to Overworld"
	MenuStyle.style_menu_button(_leave_vr_button, 18, 280, 48)
	_leave_vr_button.pressed.connect(func() -> void: leave_vr_requested.emit())
	vbox.add_child(_leave_vr_button)

	_pack_button=Button.new()
	MenuStyle.style_menu_button(_pack_button, 18, 280, 48)
	_pack_button.pressed.connect(func() -> void: world_pack_requested.emit())
	vbox.add_child(_pack_button)
	_pack_problem=Label.new()
	_pack_problem.custom_minimum_size.x=260
	_pack_problem.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_pack_problem,UITextStandard.Role.CAPTION)
	vbox.add_child(_pack_problem)
	_pack_problem.hide()

	var controls_button := Button.new()
	controls_button.text = "Controls"
	MenuStyle.style_menu_button(controls_button, 18, 280, 48)
	controls_button.pressed.connect(_on_controls)
	vbox.add_child(controls_button)

	var video_button := Button.new()
	video_button.text = "Video"
	MenuStyle.style_menu_button(video_button, 18, 280, 48)
	video_button.pressed.connect(_on_video)
	vbox.add_child(video_button)

	var performance_button := Button.new()
	performance_button.text = "Performance"
	MenuStyle.style_menu_button(performance_button, 18, 280, 48)
	performance_button.pressed.connect(_on_performance)
	vbox.add_child(performance_button)

	# Dev tool: the shared 3D Object Editor, reachable from the overworld pause screen too.
	var objects_button := Button.new()
	objects_button.text = "3D Objects"
	MenuStyle.style_menu_button(objects_button, 18, 280, 48)
	objects_button.pressed.connect(_on_objects)
	vbox.add_child(objects_button)

	var main_menu_button := Button.new()
	main_menu_button.text = "Quit to Main Menu"
	MenuStyle.style_menu_button(main_menu_button, 18, 280, 48)
	MenuStyle.style_back_button(main_menu_button)
	main_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())
	vbox.add_child(main_menu_button)

	var quit_button := Button.new()
	quit_button.text = "Quit to Desktop"
	MenuStyle.style_menu_button(quit_button, 18, 280, 48)
	MenuStyle.style_exit_button(quit_button)
	quit_button.pressed.connect(func() -> void: quit_requested.emit())
	vbox.add_child(quit_button)

	# --- Controls sub-screen (hidden until opened) ---
	_controls_panel = OverworldControlsPanel.new()
	add_child(_controls_panel)
	_controls_panel.back_requested.connect(_on_controls_back)

	# --- Video sub-screen (hidden until opened) ---
	_video_panel = OverworldVideoPanel.new()
	add_child(_video_panel)
	_video_panel.back_requested.connect(_on_video_back)

	# --- Performance sub-screen (hidden until opened) ---
	_performance_panel = OverworldPerformancePanel.new()
	add_child(_performance_panel)
	_performance_panel.back_requested.connect(_on_performance_back)

## Shows the pause menu from its top-level state: main menu visible, sub-screens hidden,
## Resume focused.
func _add_vr_button(vbox: VBoxContainer, text: String, map_id: StringName) -> void:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 18, 280, 48)
	button.pressed.connect(func() -> void: vr_requested.emit(map_id))
	_vr_launch_buttons.append(button)
	vbox.add_child(button)


func popup(in_overworld: bool = false, in_hosted_vr: bool = false, pack_mode: int = 0) -> void:
	if _is_overworld_accent != in_overworld:
		_is_overworld_accent = in_overworld
		var accent := OVERWORLD_ACCENT if in_overworld else MenuStyle.POPUP_BORDER_GOLD
		MenuStyle.apply_popup_panel(_frame, accent)
		UITextStandard.attach(_title, UITextStandard.Role.TITLE, {"color": accent})
	for button: Button in _vr_launch_buttons:
		button.visible = in_overworld and pack_mode!=2
	_leave_vr_button.visible = in_hosted_vr and pack_mode!=2
	_pack_button.visible=pack_mode!=0
	_pack_button.text="Return from Road Lab" if pack_mode==2 else "Play World Pack · Road Lab"
	_pack_problem.hide()
	input_blocked = false
	visible = true
	_controls_panel.visible = false
	_video_panel.visible = false
	_performance_panel.close()
	_menu_root.visible = true
	_resume_button.grab_focus.call_deferred()

func report_world_pack_problem(message: String) -> void:
	_pack_problem.text=message
	_pack_problem.show()


func _on_controls() -> void:
	_menu_root.visible = false
	_controls_panel.open()

func _on_controls_back() -> void:
	_controls_panel.visible = false
	_menu_root.visible = true
	_resume_button.grab_focus.call_deferred()

func _on_video() -> void:
	_menu_root.visible = false
	_video_panel.open()

func _on_video_back() -> void:
	_video_panel.visible = false
	_menu_root.visible = true
	_resume_button.grab_focus.call_deferred()

func _on_performance() -> void:
	_menu_root.visible = false
	_performance_panel.open()

## Opens the shared 3D Object Editor as a floating overlay (dev tool). It sits on the pause
## CanvasLayer's viewport and runs while the game tree is paused; this menu stays underneath and the
## editor frees itself on Esc / Close.
func _on_objects() -> void:
	ObjectEditor.open_for(self)

func _on_performance_back() -> void:
	_performance_panel.close()
	_menu_root.visible = true
	_resume_button.grab_focus.call_deferred()

## Esc resumes — but only from the main menu. While the Controls or Performance sub-screen is up
## it owns Esc (to cancel a pending rebind / back out), and while the quit confirmation is showing
## the dialog owns it (input_blocked).
func _unhandled_input(event: InputEvent) -> void:
	if not visible or input_blocked:
		return
	if _controls_panel.visible or _video_panel.visible or _performance_panel.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		resume_requested.emit()
