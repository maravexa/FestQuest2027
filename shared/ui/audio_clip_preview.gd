extends HBoxContainer
## One owned SFX audition at a time, independent of battle music and gameplay voices.
static var active: WeakRef
var choice: OptionButton
var player: AudioStreamPlayer
var play_button: Button
static func wrap(field: OptionButton) -> Control:
	var box := new(); box.choice=field
	box.set_meta("editor_audio_preview",true)
	box.add_theme_constant_override("separation",8)
	field.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	box.add_child(field)
	box.play_button=preload("res://shared/ui/audio_transport.gd").button("▶","Preview selected sound",box.toggle)
	box.add_child(box.play_button)
	field.item_selected.connect(func(_i: int): box.stop())
	box.visibility_changed.connect(func():
		if not box.is_visible_in_tree(): box.stop())
	return box
func _ready() -> void:
	player=AudioStreamPlayer.new();player.bus=&"SFX";add_child(player)
	player.finished.connect(stop)
func toggle() -> void:
	if player.playing: stop();return
	var id := str(choice.get_item_metadata(choice.selected)) if choice.selected>=0 else ""
	var stream: AudioStream
	if id.begins_with("elements_private/"):
		# Some products exclude the optional mod. Resolve only when previewing its clips.
		var path := "res://mods/iconic_elements/scripts/semantic_av.gd"
		var provider: Script = load(path) if ResourceLoader.exists(path) else null
		if provider != null: stream=provider.jukebox_stream(id.trim_prefix("elements_private/"))
	elif id not in ["","__none__"]: stream=AudioMgr.get_sound_stream(StringName(id))
	if stream==null: play_button.tooltip_text="No explicit playable clip selected";return
	if active!=null and is_instance_valid(active.get_ref()): active.get_ref().stop()
	active=weakref(self);player.stream=stream;player.volume_db=AudioMgr.sound_db(StringName(id))
	AudioMgr.play_stream(player);play_button.text="■"
func stop() -> void:
	if is_instance_valid(player): player.stop();player.stream=null
	if is_instance_valid(play_button): play_button.text="▶"
func _exit_tree() -> void: stop()
