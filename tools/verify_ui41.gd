extends Node
var checks := 0
var failures := 0
func check(value: bool, label: String) -> void:
	checks+=1
	if not value: failures+=1;push_error(label)
func settle() -> void:
	for i in 8: await get_tree().process_frame
func _ready() -> void:
	if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UI41"): AudioMgr.request_quit(2);return
	run.call_deferred()
func run() -> void:
	AudioMgr.play_music(&"menu",0)
	await settle()
	AudioMgr.set_music_paused(true)
	check(AudioMgr.music_paused and AudioMgr.current_music()==&"menu","pause retains identity")
	for player in AudioMgr._music_players:
		if player.stream!=null: check(player.stream_paused,"active fade voices paused")
	AudioMgr.set_music_paused(false)
	check(not AudioMgr.music_paused,"resume")
	check(AudioMgr.music_artist(&"battle")=="Unknown artist","honest unknown artist")
	check(AudioMgr.music_artist(&"menu")=="RandomMind","embedded original artist")
	var choice := OptionButton.new();choice.add_item("test");choice.set_item_metadata(0,"cc0_fire_attack_cast")
	var preview=preload("res://shared/ui/audio_clip_preview.gd").wrap(choice);add_child(preview)
	# Select an existing registered clip rather than assume a semantic ID spelling.
	choice.set_item_metadata(0,str(AudioMgr.sound_ids()[0]));preview.toggle()
	check(preview.player.playing,"selected clip plays")
	check(AudioMgr.current_music()==&"menu","preview preserves music")
	var second_choice := OptionButton.new();second_choice.add_item("test");second_choice.set_item_metadata(0,choice.get_item_metadata(0))
	var second=preload("res://shared/ui/audio_clip_preview.gd").wrap(second_choice);add_child(second);second.toggle()
	check(not preview.player.playing and second.player.playing,"single preview ownership")
	second_choice.item_selected.emit(0);check(not second.player.playing,"selection stops prior clip")
	second.toggle();second.hide();check(not second.player.playing,"hide stops preview")
	preview.queue_free();second.queue_free();await settle()
	for cycle in 3:
		var dropdown=preload("res://shared/ui/radio_dropdown.gd").new();add_child(dropdown);await settle()
		check(dropdown._radio.compact_radio and dropdown._radio.radio_mode,"radio console")
		dropdown._radio._toggle_music();check(AudioMgr.music_paused,"radio pauses")
		dropdown._radio._toggle_music();check(not AudioMgr.music_paused,"radio resumes")
		dropdown._radio._step_track(1);check(AudioMgr.current_music()!=&"","track navigation")
		var track=AudioMgr.current_music();dropdown._close();await settle()
		check(AudioMgr.current_music()==track,"close retains soundtrack")
	var owner := Control.new();add_child(owner)
	var sound := SoundButton.new();owner.add_child(sound);sound.open_popup();await settle()
	check(sound._popup != null and sound._popup._radio.compact_radio,"actual SoundButton opens radio")
	check(preload("res://shared/util/gameplay_input_guard.gd").blocked(owner),"Elements/gameplay input guard sees radio")
	owner.hide();await settle()
	check(sound._popup==null,"owner hidden closes root dropdown")
	check(not preload("res://shared/util/gameplay_input_guard.gd").blocked(owner),"input guard releases after close")
	owner.show();sound.open_popup();await settle();owner.queue_free();await settle()
	check(get_tree().get_nodes_in_group("audio_radio_dropdown").is_empty(),"scene teardown retires radio")
	var semantic := preload("res://mods/iconic_elements/scripts/semantic_av.gd")
	DevTools.set_dev_tools_enabled(true)
	var private_choice := OptionButton.new();private_choice.add_item("Original")
	private_choice.set_item_metadata(0,"elements_private/2441")
	var private_preview=preload("res://shared/ui/audio_clip_preview.gd").wrap(private_choice);add_child(private_preview)
	if semantic.private_enabled():
		private_preview.toggle();check(private_preview.player.stream is AudioStreamMP3 and private_preview.player.stream.data==semantic.jukebox_stream("2441").data,"actual original clock selection resolves exact stream")
		private_preview.stop()
	private_preview.queue_free();await settle()
	var holder := VBoxContainer.new();holder.size=Vector2(900,200);add_child(holder)
	var a := OptionButton.new();a.add_item("Fire")
	var b := OptionButton.new();b.add_item("Storm")
	var row_a=preload("res://shared/ui/editor_field_row.gd").create("Element",a)
	var row_b=preload("res://shared/ui/editor_field_row.gd").create("Longer field caption",b)
	holder.add_child(row_a);holder.add_child(row_b);await settle()
	check(absf(a.size.x-b.size.x)<1 and absf(a.global_position.x-b.global_position.x)<1,"equal dropdown columns independent of caption")
	check(a.get_theme_font_size("font_size")>=22,"larger dropdown type")
	var box := CheckBox.new();preload("res://shared/ui/editor_field_row.gd").style_field(box)
	check(box.has_theme_icon_override("unchecked") and box.custom_minimum_size.y>=56,"visible checkbox frame and height")
	box.free();holder.queue_free();await settle()
	var click_state := {"count":0}
	var behind := Button.new();behind.text="Gameplay action";behind.size=Vector2(200,56)
	behind.position=Vector2(80,get_viewport().get_visible_rect().size.y-80)
	behind.pressed.connect(func():click_state.count+=1);add_child(behind)
	var radio=preload("res://shared/ui/radio_dropdown.gd").new();get_tree().root.add_child(radio);await settle()
	await click_at(behind.get_global_rect().get_center())
	check(click_state.count==0,"outside dismissal click does not trigger gameplay button")
	check(not is_instance_valid(radio),"outside click dismisses radio")
	await click_at(behind.get_global_rect().get_center())
	check(click_state.count==1,"fresh click reaches gameplay after dismissal")
	behind.queue_free();await settle()
	check(not get_tree().paused,"no gameplay tree pause")
	print("UI41 checks=%d failures=%d"%[checks,failures])
	AudioMgr.request_quit(1 if failures else 0)

func click_at(point: Vector2) -> void:
	var event := InputEventMouseButton.new();event.position=point;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=true
	get_viewport().push_input(event,true)
	event=InputEventMouseButton.new();event.position=point;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=false
	get_viewport().push_input(event,true)
	await settle()
