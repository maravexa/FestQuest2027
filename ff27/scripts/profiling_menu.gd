## ProfilingMenu — launches real runtime targets with a bounded monitor capture.
class_name ProfilingMenu
extends Control

const MAIN_MENU := "res://ff27/scenes/main_menu.tscn"
const ProfilingSessionScript := preload("res://ff27/scripts/profiling_session.gd")
const CASES := [
	["Icons TD", "td_manual_high_wave", "res://icons_td/scenes/td_main.tscn", "Start a late wave, then leave it running; capture begins after five seconds."],
	["Empire Icon", "empire_populated_skirmish", "res://empire_icon/scenes/ei_main.tscn", "Start a populated skirmish; close popups for the baseline."],
	["FestQuest Overworld", "ff27_streaming_route", "res://ff27/scenes/overworld.tscn", "Move continuously across chunk boundaries during capture."],
	["Icons & Minions", "tcg_jukebox_visualizer", "res://icons_tcg/scenes/tcg_main.tscn", "Open the Jukebox visualizer and play music during capture."],
]

func _ready() -> void:
	var bg := ColorRect.new(); bg.color = Color("101018"); bg.set_anchors_preset(Control.PRESET_FULL_RECT); add_child(bg)
	var center := CenterContainer.new(); center.set_anchors_preset(Control.PRESET_FULL_RECT); add_child(center)
	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 12); center.add_child(box)
	var title := Label.new(); MenuStyle.style_heading(title, "PROFILING", 42); box.add_child(title)
	var note := Label.new(); note.text = "Each test warms up for 5 s, captures 30 s at 4 Hz, then saves JSON to user://profiling/."; note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; note.custom_minimum_size = Vector2(560, 0); box.add_child(note)
	for row: Array in CASES:
		var b := Button.new(); b.text = String(row[0]); b.tooltip_text = String(row[3]); MenuStyle.style_menu_button(b, 18, 520, 48); b.pressed.connect(_launch.bind(String(row[1]), String(row[2]))); box.add_child(b)
	var back := Button.new(); back.text = "Back"; MenuStyle.style_menu_button(back, 18, 520, 48); MenuStyle.style_back_button(back); back.pressed.connect(func(): get_tree().change_scene_to_file(MAIN_MENU)); box.add_child(back)

func _launch(case_id: String, scene_path: String) -> void:
	var session: Node = ProfilingSessionScript.new()
	get_tree().root.add_child(session)
	session.begin(case_id)
	get_tree().change_scene_to_file(scene_path)
