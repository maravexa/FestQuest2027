extends AcceptDialog
const Bundle = preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd")
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
var _message: Label
var _enabled: CheckButton
var _picker: FileDialog

func _ready() -> void:
	title = "Private development audio"
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	add_child(body)
	var info := Label.new()
	info.text = "Import your private sound bundle, then enable it below.\nThis build does not include the original effects."
	body.add_child(info)
	var button := Button.new()
	button.text = "Import sound bundle…"
	button.pressed.connect(_choose)
	body.add_child(button)
	_enabled = CheckButton.new()
	_enabled.text = "Enable private original effects"
	_enabled.set_pressed_no_signal(Bundle.enabled())
	_enabled.toggled.connect(func(value: bool):
		var error := Bundle.set_enabled(value)
		_message.text = error if not error.is_empty() else ("Private effects enabled." if value else "Using standard effects.")
		_enabled.set_pressed_no_signal(Bundle.enabled())
	)
	body.add_child(_enabled)
	var preview := Button.new()
	preview.text = "Preview poison sound"
	preview.pressed.connect(func(): AV.play({"type": "semantic_av", "semantic": "poison_applied"}))
	body.add_child(preview)
	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.x = 440
	body.add_child(_message)
	_picker = FileDialog.new()
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_picker.use_native_dialog = true
	_picker.filters = PackedStringArray(["*.json;Elements private audio;application/json"])
	_picker.file_selected.connect(_import)
	add_child(_picker)

func _choose() -> void:
	if OS.has_feature("android") and not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		_message.text = "Native file selection is unavailable. No storage permission was requested."
		return
	_picker.popup_centered_ratio(0.8)

func _import(path: String) -> void:
	var error := Bundle.import_path(path)
	_message.text = error if not error.is_empty() else "33 clips verified. Enable private effects to use them."
